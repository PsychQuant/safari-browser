#!/usr/bin/env python3
"""Run XCTest with evidence of suite completion, not only process exit (#141).

Also records the machine's state for a slow run (#274); that part is evidence only.
"""
import codecs
import math
import os
import re
import signal
import subprocess
import sys
import threading
import time

# #274: in one full run every spawn with an argument list of about 1 MiB took
# about 1.2 s instead of about 3 ms, and nothing afterwards reproduced it. The
# functions below record the machine's state before the run and again at the
# first "Command timed out", and list the slowest tests, so the next slow run
# leaves something to compare. They write to stderr, catch their own errors,
# and take no part in the verdict.
STATE_COMMANDS = (['memory_pressure'], ['vm_stat'], ['sysctl', 'vm.swapusage'])
REFERENCE_ARGUMENT = 'x' * 60_000
REFERENCE_ARGUMENT_COUNT = 15
TEST_CASE = re.compile(r"^Test Case '(.+)' (passed|failed) \((\d+\.\d+) seconds\)")


def spawn_seconds(arguments):
    started = time.monotonic()
    subprocess.run(['/usr/bin/true', *arguments], env={}, stdin=subprocess.DEVNULL,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30, check=True)
    return time.monotonic() - started


def capture_machine_state(label):
    try:
        report = [f'[run-unit-tests] machine state ({label}):']
        try:
            report.append('  load average: %.2f %.2f %.2f' % os.getloadavg())
        except Exception as error:
            report.append(f'  load average: unavailable ({error})')
        for command in STATE_COMMANDS:
            report.append('  $ ' + ' '.join(command))
            try:
                done = subprocess.run(command, stdin=subprocess.DEVNULL, capture_output=True,
                                      text=True, errors='replace', timeout=10)
                body = done.stdout.rstrip() or f'(no output, exit status {done.returncode})'
            except Exception as error:
                body = f'unavailable ({type(error).__name__}: {error})'
            report.extend('    ' + line for line in body.splitlines())
        try:
            size = len(REFERENCE_ARGUMENT) * REFERENCE_ARGUMENT_COUNT
            large = spawn_seconds([REFERENCE_ARGUMENT] * REFERENCE_ARGUMENT_COUNT)
            report.append(f'  reference spawn: {large:.4f} s with a {size}-byte argument list, '
                          f'{spawn_seconds([]):.4f} s with none')
        except Exception as error:
            report.append(f'  reference spawn: unavailable ({type(error).__name__}: {error})')
        sys.stderr.write('\n'.join(report) + '\n')
        sys.stderr.flush()
    except Exception:
        pass


def report_slowest(lines, count=10):
    try:
        timed = []
        for line in lines:
            match = TEST_CASE.match(line)
            if match:
                timed.append((float(match.group(3)), match.group(1), match.group(2)))
        if not timed:
            return
        timed.sort(key=lambda entry: -entry[0])
        report = [f'[run-unit-tests] slowest tests ({min(count, len(timed))} of {len(timed)}):']
        report.extend(f'  {seconds:9.3f} s  {name} ({outcome})' for seconds, name, outcome in timed[:count])
        sys.stderr.write('\n'.join(report) + '\n')
        sys.stderr.flush()
    except Exception:
        pass


# #453: a test that never returns must not hold the run for ever; it cannot end itself. The limit is on silence, not
# on the whole run, and wide: a slow build, or output that XCTest holds back, is silent for minutes.
SILENCE_LIMIT = 1800
LONGEST_LIMIT = 86400  # a wait far above this overflows, and the run would have no limit at all


def silence_limit():
    text = os.environ.get('UNIT_TEST_SILENCE_LIMIT', str(SILENCE_LIMIT))
    try:
        seconds = float(text)
    except ValueError:
        seconds = math.nan
    if not 0 < seconds <= LONGEST_LIMIT:  # false for nan as well
        sys.exit(refuse(f'UNIT_TEST_SILENCE_LIMIT must be a number of seconds above 0 and at most {LONGEST_LIMIT}, not {text!r}.'))
    return seconds


def refuse(message):
    print(f'run-unit-tests: {message}', file=sys.stderr)
    return 2


def process_tree(root):
    """The process and everything started below it: SwiftPM may run the tests in a process group of their own."""
    output = subprocess.run(['/bin/ps', '-axo', 'pid=,ppid='], capture_output=True, text=True, timeout=30).stdout
    children = {}
    for line in output.splitlines():
        pid, parent = map(int, line.split())
        children.setdefault(parent, []).append(pid)
    tree = [root]
    for pid in tree:
        tree.extend(children.get(pid, []))
    return tree


def lines_of(stream, heard):
    """The lines of a binary stream. `heard` is told of every piece, with what came after the last whole line."""
    decoder = codecs.getincrementaldecoder('utf-8')('replace')
    rest = ''
    while chunk := stream.read1(65536):
        *whole, rest = (rest + decoder.decode(chunk)).split('\n')
        heard(rest)
        for line in whole:
            yield line + '\n'
    rest += decoder.decode(b'', True)
    if rest:
        yield rest


class Watchdog(threading.Thread):
    """Ends the run, and reports it as failed, when it has written nothing for `limit` seconds. Once `swift` has ended,
    its output has GRACE seconds (at most the limit) to end as well: what still writes then is not the run any more."""

    GRACE = 15

    def __init__(self, child, limit, lines):
        super().__init__(daemon=True)
        self.child, self.limit, self.lines = child, limit, lines
        self.last_heard = time.monotonic()
        self.unfinished = ''
        self.finished = threading.Event()
        self.expired = False

    def heard(self, unfinished):
        self.last_heard, self.unfinished = time.monotonic(), unfinished

    def run(self):
        ended = None
        while not self.finished.wait(min(self.limit / 4, 1)):
            now = time.monotonic()
            if ended is None and self.child.poll() is not None:
                ended = now
            grace = min(self.GRACE, self.limit)
            if ended is not None and now - ended >= grace:
                why = f'swift has ended, but a process it left behind still holds its output after {grace:g} s'
                break
            if ended is None and now - self.last_heard >= self.limit:
                why = (f'no output for {self.limit:g} s; the run is ended. XCTest may hold lines back, so the test '
                       'that hangs can be a later one than the last lines name')
                break
        else:
            return
        self.expired = True
        # First the processes, then the words: writing can fail or block.
        listed = self.end_processes()
        last = ''.join(self.lines[-5:]) + self.unfinished or '(nothing at all)'
        left = '' if listed else ' The processes could not be listed, so some of them may still run.'
        try:
            sys.stderr.write(f'FAIL: {why}.{left} The last lines:\n{last.rstrip()}\n')
            sys.stderr.flush()
        except (OSError, ValueError):
            pass
        # Something that is not below the child may still hold the pipe that the main thread reads.
        if not self.finished.wait(10):
            os._exit(1)

    def end_processes(self):
        """False when only `swift` itself could be named."""
        tree, listed = [self.child.pid], False
        for _ in range(3):
            try:
                tree, listed = process_tree(self.child.pid), True
                break
            except (OSError, subprocess.SubprocessError, ValueError):
                pass
        for pid in tree:
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
        return listed


def main():
    limit = silence_limit()
    capture_machine_state('before the run')
    # SwiftPM can propagate an XCTest child's early _exit(0) as success.
    # Require the outer suite summary; a completed individual class is not
    # proof that the remainder of the suite ran. Swift Testing's separate
    # zero-test footer must not mask the XCTest summary.
    child = subprocess.Popen(
        ['swift', 'test', *sys.argv[1:]],
        env=dict(os.environ, SKIP_E2E='1'),
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    lines = []
    watchdog = Watchdog(child, limit, lines)
    watchdog.start()
    capture = None
    try:
        for line in lines_of(child.stdout, watchdog.heard):
            sys.stdout.write(line)
            sys.stdout.flush()
            lines.append(line)
            if capture is None and 'Command timed out' in line:
                # On its own thread: reading the child's output must not wait
                # for the capture, or a full pipe would slow the tests it times.
                capture = threading.Thread(
                    target=capture_machine_state, args=('after the first "Command timed out"',), daemon=True)
                try:
                    capture.start()
                except Exception:
                    pass
        code = child.wait()
        watchdog.finished.set()
    except KeyboardInterrupt:
        child.terminate()
        child.wait()
        return 130
    if watchdog.expired:
        watchdog.join(timeout=10)  # it says why
        return 1
    if capture is not None and capture.ident is not None:
        capture.join(timeout=120)
    report_slowest(lines)
    if code != 0:
        return code if code > 0 else 1
    # #357: XCTest writes skips between `with` and the failure count
    # ("with 13 tests skipped and 0 failures"). A skip is not a failure, so the
    # clause is optional, and only there; the failure count must still be 0.
    summary = re.search(
        r"^Test Suite '(?:All tests|Selected tests)' passed at [^\n]+\n"
        r"\s*Executed ([1-9][0-9]*) tests?, with (?:([1-9][0-9]*) tests? skipped and )?0 failures \(0 unexpected\)",
        ''.join(lines), re.MULTILINE,
    )
    if summary is None:
        print('FAIL: XCTest completion summary missing or invalid; exit 0 alone is insufficient.', file=sys.stderr)
        return 1
    executed, skipped = summary.group(1), summary.group(2)
    if skipped is None:
        print(f'Verified XCTest completion: {executed} tests.')
    else:
        print(f'Verified XCTest completion: {executed} tests ({skipped} skipped).')
    return 0


if __name__ == '__main__':
    sys.exit(main())
