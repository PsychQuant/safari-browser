#!/usr/bin/env python3
"""Run XCTest with evidence of suite completion, not only process exit (#141).

Also records the machine's state for a slow run (#274); that part is evidence only.
"""
import io
import json
import math
import os
import queue
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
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
        say('\n'.join(report))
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
        say('\n'.join(report))
    except Exception:
        pass


# #453: a test that never returns must not hold the run for ever; it cannot end itself. The limit is on silence, not
# on the whole run, and wide: a slow build is silent for minutes.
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


def say(message, limit=None):
    """To stderr, which can be gone as well: that decides nothing. A full pipe is waited for, `limit` seconds at most."""
    try:
        try:
            descriptor = sys.stderr.fileno()
        except io.UnsupportedOperation:
            sys.stderr.write(message + '\n')
            sys.stderr.flush()
            return
        sys.stderr.flush()
        write_all(descriptor, (message + '\n').encode(sys.stderr.encoding or 'utf-8', sys.stderr.errors or 'strict'), limit)
    except (OSError, ValueError):
        pass


def write_all(descriptor, data, limit=None):
    end = None if limit is None else time.monotonic() + limit
    while data:
        try:
            data = data[os.write(descriptor, data):]
        except BlockingIOError:  # a pipe that was set not to block, and is full
            left = None if end is None else end - time.monotonic()
            if left is not None and left <= 0:
                raise TimeoutError('nobody reads what is written') from None
            select.select([], [descriptor], [], left)


def refuse(message):
    say(f'run-unit-tests: {message}')
    return 2


def processes(timeout=30):
    """Every process, with its parent and when it was started: a number alone can be that of another one by now."""
    output = subprocess.run(['/bin/ps', '-axo', 'pid=,ppid=,lstart='], capture_output=True, text=True, timeout=timeout,
                            check=True).stdout
    table = {}
    for line in output.splitlines():
        pid, parent, begun = line.split(None, 2)
        table[int(pid)] = int(parent), begun
    if os.getpid() not in table:
        raise ValueError('the list of processes is not complete')
    return table


def below(roots, table):
    """These processes and everything started below them: SwiftPM may run the tests in a process group of their own."""
    if not all(root in table for root in roots):
        raise ValueError('the list of processes is not complete')
    children, tree = {}, list(roots)
    for pid, (parent, _) in table.items():
        children.setdefault(parent, []).append(pid)
    for pid in tree:
        tree.extend(child for child in children.get(pid, []) if child not in tree)
    return tree


# #528: what a silent run was doing is gone with its processes. A test that hangs often waits for one it started.
TEST_PROCESSES = ('xctest', 'swiftpm-testing-helper')
SAMPLE = '/usr/bin/sample'
MOST_STACKS = 8   # processes whose call stacks are read
LOOK_LIMIT = 60   # seconds for all of it
LONGEST_COMMAND = 200


def shown(line):
    """An argument can be a whole script."""
    return line if len(line) <= LONGEST_COMMAND else line[:LONGEST_COMMAND] + '…'


class Look(threading.Thread):
    """Which processes run, and the call stacks of the test process and of those below it. What was read by the time that
    the limit has passed is kept."""

    def __init__(self, root):
        super().__init__(daemon=True)
        self.root = root
        self.until = time.monotonic() + .9 * LOOK_LIMIT  # the rest is for the end of the last program, and to clean up
        self.begun = {}      # when each process of the run was started
        self.listed = []     # the lines of `ps` about them
        self.stacks = None   # the file with the call stacks
        self.unread = {}     # why there is no call stack of a process in it; None while nothing else is known
        self.folder = None
        self.sample = None   # the program that reads one of them
        self.over = False    # nothing more is to be started
        self.late = False    # the limit has passed before it was done
        self.interrupted = False
        self.error = None
        self.ended = threading.Event()  # a `join` that was interrupted can take the thread for ended in some versions of Python

    def take(self):
        """Evidence only: it takes a limited time, and whether it works decides nothing. Ctrl-C ends it, and the run is
        then ended as without it."""
        try:
            try:
                self.folder = tempfile.mkdtemp()  # here, so that it is known when somebody interrupts this
            except OSError as error:
                self.error = f'{type(error).__name__}: {error}'
            self.start()
            self.late = not self.wait(LOOK_LIMIT)
        except RuntimeError as error:  # no thread could be started
            self.error = f'{type(error).__name__}: {error}'
        except KeyboardInterrupt:
            self.interrupted = True
        finally:
            self.clean()

    def clean(self):
        """Ends the program that reads and deletes its folder. It can be interrupted, and called again."""
        self.over = True
        if self.sample is not None and self.sample.poll() is None:
            self.sample.kill()
        if self.interrupted and self.ident is not None:  # not before the thread had begun
            self.wait(GRACE)  # it has nothing to wait for any more
        if self.folder is not None:
            shutil.rmtree(self.folder, ignore_errors=True)

    def wait(self, limit):
        return self.ended.wait(limit)

    def run(self):
        try:
            self.read()
        except Exception as error:
            self.error = f'{type(error).__name__}: {error}'
        finally:
            self.ended.set()

    def left(self):
        return max(self.until - time.monotonic(), .01)

    def ps(self, columns):
        lines = subprocess.run(['/bin/ps', '-o', columns, '-p', ','.join(map(str, self.begun))], capture_output=True,
                               text=True, errors='replace', timeout=self.left()).stdout.splitlines()
        if not lines:
            raise ValueError('ps says nothing about them')
        return lines

    def read(self):
        table = processes(self.left())
        self.begun = {pid: table[pid][1] for pid in below([self.root], table)}
        self.listed = self.ps('pid=,ppid=,etime=,command=')
        named = (line.split(None, 1) for line in self.ps('pid=,comm='))
        stuck = below([int(name[0]) for name in named
                       if len(name) == 2 and os.path.basename(name[1]) in TEST_PROCESSES], table)
        self.unread = {pid: None if place < MOST_STACKS else f'only {MOST_STACKS} are read' for place, pid in enumerate(stuck)}
        for place, pid in enumerate(stuck[:MOST_STACKS] if self.folder else []):
            part = os.path.join(self.folder, str(pid))
            # Half of what is left, so that one that takes too long does not cost the others theirs.
            most = self.left() if place == len(stuck[:MOST_STACKS]) - 1 else self.left() / 2
            try:
                self.sample = subprocess.Popen([SAMPLE, str(pid), '1', '-mayDie', '-file', part], stdin=subprocess.DEVNULL,
                                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                if self.over:
                    self.sample.kill()
                self.sample.wait(timeout=most)
            except subprocess.TimeoutExpired:
                self.sample.kill()
                self.sample.wait()
                self.unread[pid] = f'not in {most:.0f} s'
                continue
            except OSError as error:
                self.unread[pid] = f'{SAMPLE}: {error.strerror}'
                continue
            if self.over:
                return
            if not os.path.exists(part):
                self.unread[pid] = f'{SAMPLE} gave none'
                continue
            with open(part, errors='replace') as file:
                text = file.read()
            if self.stacks is None:
                descriptor, self.stacks = tempfile.mkstemp(prefix='run-unit-tests-', suffix='-stacks.txt')
                os.close(descriptor)
            with open(self.stacks, 'a') as file:
                file.write(text + '\n')
            del self.unread[pid]

    def words(self):
        said, missing = '', []
        if self.listed:
            said += 'Its processes (number, parent, running for, command):\n' + ''.join(f'  {shown(line)}\n' for line in self.listed)
        if self.stacks is not None:
            said += f'The call stacks of the test process and of those below it are in {self.stacks}.\n'
        if self.unread:
            unknown = f'not in {LOOK_LIMIT} s' if self.late else 'interrupted' if self.interrupted else 'not read'
            missing.append('no call stack of ' + ', '.join(f'{pid} ({why or unknown})' for pid, why in list(self.unread.items())))
        if self.error is not None:
            missing.append(self.error)
        if self.interrupted:
            missing.append('interrupted')
        elif self.late and self.error is None:
            missing.append(f'not in {LOOK_LIMIT} s')
        if missing:
            said += f'What its processes were doing could not all be read: {"; ".join(missing)}.\n'
        return said


class Output(threading.Thread):
    """Reads what the run writes, as fast as it comes. How fast the lines are passed on, or whether anybody reads them,
    says nothing about the run, so it is only here that output is timed."""

    def __init__(self, stream):
        super().__init__(daemon=True)
        self.stream = stream
        self.pieces = queue.SimpleQueue()  # None is the end
        self.last_heard = time.monotonic()
        self.ended = False
        self.rest = b''  # the start of a line that has no end yet, of what was taken from `pieces`

    def run(self):
        try:
            while chunk := os.read(self.stream.fileno(), 65536):
                self.last_heard = time.monotonic()
                self.pieces.put(chunk)
        finally:
            self.last_heard = time.monotonic()
            self.ended = True
            self.pieces.put(None)

    def take(self, piece):
        """The lines that end with this piece. No byte of a character of UTF-8 looks like a line end, so the bytes can be
        cut. A CR at the end may be half of a CR LF."""
        data = self.rest + piece
        cut = data.rfind(b'\n') + 1
        whole, rest = data[:cut], data[cut:]
        if b'\r' in rest[:-1]:
            cut = rest[:-1].rfind(b'\r') + 1
            whole, rest = whole + rest[:cut], rest[cut:]
        self.rest = rest
        return [text + '\n' for text in as_text(whole).split('\n')[:-1]]  # `splitlines` would cut at other characters as well

    def finish(self, line, seconds):
        """What came after `follow` had stopped. The end of the output is near when the processes of the run have ended;
        one that has left the tree can hold it open, so this waits for `seconds` at most."""
        until, there = time.monotonic() + seconds, self.pieces.qsize()
        while not (self.ended and self.pieces.empty()) and (there > 0 or time.monotonic() < until):
            there -= 1
            try:
                piece = self.pieces.get(timeout=max(until - time.monotonic(), 0) + .01)
            except queue.Empty:
                return
            if piece is None:
                return
            for text in self.take(piece):
                line(text)


NOT_PASSED_ON_NOW = 'what the run writes cannot be passed on ({}); the run is ended'
GRACE = 15  # seconds that the output has to end in once `swift` has ended
PAUSE = 1   # between two looks at a silent run
SOON = 5    # seconds that the output has to end in once the processes of the run are ended


def as_text(data):
    """Line ends are read as a text file's are. What a test prints must not decide the run: a byte that is no UTF-8 is
    kept, and `Passer` writes it on as it came."""
    return data.replace(b'\r\n', b'\n').replace(b'\r', b'\n').decode('utf-8', 'surrogateescape')


def follow(child, limit, line, look=lambda: None, output=None):
    """Hands each line of the run to `line` until `swift` and its output have ended. Returns None then, or why the run
    has to be ended, with the start of a line that was not finished. `look` is called again and again meanwhile, and ends
    this with an `OSError` when what the run writes cannot be passed on."""
    output = output or Output(child.stdout)
    output.start()
    swift_ended = None
    while True:
        try:
            look()
        except OSError as error:
            return NOT_PASSED_ON_NOW.format(error), as_text(output.rest)  # `finish` takes what was read by now
        try:
            piece = output.pieces.get(timeout=min(limit / 4, PAUSE))
        except queue.Empty:
            piece = b''
            now = time.monotonic()
            if child.poll() is None and now - output.last_heard >= limit:
                return f'no output for {limit:g} s; the run is ended', as_text(output.rest)
        if piece is None:
            break
        for text in output.take(piece):
            line(text)
        if swift_ended is None and child.poll() is not None:
            swift_ended = time.monotonic()
        # What still writes once `swift` has ended is not the run any more.
        grace = min(GRACE, limit)
        if swift_ended is not None and not output.ended and time.monotonic() - swift_ended >= grace:
            return f'swift has ended, but a process it left behind still holds its output after {grace:g} s', as_text(output.rest)
    if output.rest:
        line(as_text(output.rest))
        output.rest = b''
    while child.poll() is None:
        try:
            look()
        except OSError as error:
            return NOT_PASSED_ON_NOW.format(error), ''
        left = output.last_heard + limit - time.monotonic()
        if left <= 0:
            return f'swift closed its output and did not end for {limit:g} s; the run is ended', ''
        try:
            child.wait(timeout=min(left, PAUSE))
        except subprocess.TimeoutExpired:
            pass
    return None


def end_processes(child, begun):
    """False when not all of them could be named. `begun` has the processes that were there before, or is None when they
    could not be listed; `swift` can have ended since, and then nothing says that they are of this run but their number
    and when they were started."""
    known, begun = begun is not None, begun or {}
    for _ in range(3):
        alive = child.poll() is None  # else its number may be another process's by now
        try:
            table = processes()
            tree = below(([child.pid] if alive else [])
                         + [pid for pid, when in begun.items() if pid != child.pid and table.get(pid, (0, ''))[1] == when], table)
            listed = known or alive
            break
        except (OSError, subprocess.SubprocessError, ValueError):
            tree, listed = [child.pid] if alive else [], known and not alive and not begun
    for pid in tree:
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
    return listed


# #343: `started` can come behind what a test wrote without a line end.
STARTED_OR_ENDED = re.compile(r"Test Case '(.+?)' (started\.|(?:passed|failed|skipped) \()")


class Events:
    """Swift Testing writes what happens into a file as well, one JSON object a line, as it happens. Its lines for people
    do not tell a start from an error that quotes one (#538). `swift test` has to know the option (6.4.4 does)."""

    def __init__(self):
        self.folder = self.path = None
        try:
            self.folder = tempfile.mkdtemp(prefix='run-unit-tests-')
            self.path = os.path.join(self.folder, 'events')
        except OSError as error:  # the tests run without it, and only the tests of XCTest are named after a hang
            say(f'run-unit-tests: no folder for the events of Swift Testing ({error}).')

    def arguments(self):
        return [] if self.path is None else ['--event-stream-output-path', self.path]

    def running(self):
        """The tests that have started and not ended, each with its file and line."""
        try:
            with open(self.path, encoding='utf-8', errors='replace') as file:
                lines = file.read().split('\n')
        except (OSError, TypeError):
            return []
        tests, running = set(), []
        for line in lines:
            try:
                record = json.loads(line)
                about, kind = record['payload'], record['payload']['kind']
                if record['kind'] == 'test' and kind == 'function':
                    tests.add(about['id'])
                elif kind == 'testStarted' and about['testID'] in tests:  # the other ones are suites
                    running.append(about['testID'])
                elif kind == 'testEnded' and about['testID'] in running:
                    running.remove(about['testID'])
            except (ValueError, KeyError, TypeError):  # the last line can be half written
                pass
        return running

    def remove(self):
        if self.folder is not None:
            shutil.rmtree(self.folder, ignore_errors=True)


def not_ended(lines, events=None):
    """What the lines of XCTest and the events of Swift Testing say about the test that hangs."""
    running = {}
    for line in lines:
        for name, what in STARTED_OR_ENDED.findall(line):
            running[name] = what == 'started.'
    running = [name for name, runs in running.items() if runs] + (events.running() if events else [])
    if not running:
        return 'No test was running.'
    return 'These tests had started and not ended: ' + ', '.join(running) + '.'


def keep(output):
    """Writes the whole output to a file, for whoever ran this behind a filter, and says where it is."""
    path = None
    try:
        descriptor, path = tempfile.mkstemp(prefix='run-unit-tests-', suffix='.log')
        with open(descriptor, 'wb') as file:
            file.write(output.encode('utf-8', 'surrogateescape'))
        return f'The whole output is in {path}.'
    except OSError as error:
        if path is not None:
            try:
                os.unlink(path)  # a part of the output would be taken for all of it
            except OSError:
                pass
        return f'The whole output could not be kept ({error}).'


def end_run(child, why, lines, rest, passer, output=None, events=None):
    alive = child.poll() is None
    # Nobody can see how a run without a reader goes on, so that one is ended at once.
    look = Look(child.pid) if alive and passer.failure is None else None
    if look:
        try:
            look.take()
        except KeyboardInterrupt:  # a second one, or while it cleaned up
            look.interrupted = True
            look.clean()
    # First the processes, then the words: writing can fail or block.
    left = '' if end_processes(child, (look.begun or None) if look else {}) else ' The processes could not be listed, so some of them may still run.'
    doing = look.words() if look else ''
    if output is not None:
        def more(line):
            lines.append(line)
            passer.lines.put(line)
        before = len(lines), rest
        output.finish(more, SOON if alive else 0)
        rest = as_text(output.rest)
        if doing and (len(lines), rest) != before:
            doing += 'It wrote more while this was read.\n'
    last = ''.join(lines[-5:]) + rest or '(nothing at all)'
    passer.lines.put(rest)
    passer.lines.put(None)
    passer.join(timeout=GRACE)  # so that the words come after the lines, if somebody reads them
    say(f"FAIL: {why}.{left} {not_ended([*lines, rest], events)}\n{doing}{keep(''.join(lines) + rest)}\nThe last lines:\n{last.rstrip()}",
        GRACE if look and look.interrupted else None)
    if look and look.interrupted:
        return 130  # who pressed Ctrl-C does not wait for a reader; the whole output is in the file
    passer.join()  # nothing of the run is left by now; whoever reads late still gets all of it
    if passer.failure is not None:
        say(NOT_PASSED_ON.format(passer.failure))
    return 1


NOT_PASSED_ON = 'FAIL: what the run wrote could not be passed on ({}).'


class Passer(threading.Thread):
    """Writes the lines of the run on. Nobody may be reading them, so nothing else waits for this until the run has
    ended. It writes to the descriptor itself: a lock of `sys.stdout` that is held at the exit would crash it."""

    def __init__(self, descriptor):
        super().__init__(daemon=True)
        self.descriptor = descriptor
        self.lines = queue.SimpleQueue()  # None is the end; an event is set when what came before it is written
        self.failure = None

    def run(self):
        while (line := self.lines.get()) is not None:
            if isinstance(line, threading.Event):
                line.set()
                continue
            data = line.encode('utf-8', 'surrogateescape')
            try:
                write_all(self.descriptor, data)
            except OSError as error:
                self.failure = error
                return

    def drain(self):
        """Waits until everything is written, or cannot be."""
        written = threading.Event()
        self.lines.put(written)
        while not written.wait(.1) and self.is_alive():
            pass

    def look(self):
        if self.failure is not None:
            raise self.failure


def run(child, limit, passer, events=None):
    lines = []
    capture = None

    def heard(line):
        nonlocal capture
        lines.append(line)
        if capture is None and 'Command timed out' in line:
            # On its own thread: the lines after this one must not wait for the capture.
            capture = threading.Thread(
                target=capture_machine_state, args=('after the first "Command timed out"',), daemon=True)
            try:
                capture.start()
            except Exception:
                pass
        passer.lines.put(line)

    output = Output(child.stdout)
    stopped = follow(child, limit, heard, passer.look, output)
    if stopped is not None:
        return end_run(child, stopped[0], lines, stopped[1], passer, output, events)
    passer.drain()
    if capture is not None and capture.ident is not None:
        capture.join(timeout=120)
    report_slowest(lines)
    status, words = verdict(child.returncode, ''.join(lines))
    # The verdict comes last, and goes the way of all output: it is not lost, and does not fail, for another reason.
    if status == 0:
        passer.lines.put(words + '\n')
    passer.lines.put(None)
    passer.join()
    if passer.failure is not None:
        say(NOT_PASSED_ON.format(passer.failure))
        return 1
    if status != 0 and words:
        say(words)
    return status


def verdict(code, output):
    """The exit status for a run that has ended, and what to say about it."""
    if code != 0:
        return (code if code > 0 else 1), ''
    # #357: XCTest writes skips between `with` and the failure count
    # ("with 13 tests skipped and 0 failures"). A skip is not a failure, so the
    # clause is optional, and only there; the failure count must still be 0.
    summary = re.search(
        r"^Test Suite '(?:All tests|Selected tests)' passed at [^\n]+\n"
        r"\s*Executed ([1-9][0-9]*) tests?, with (?:([1-9][0-9]*) tests? skipped and )?0 failures \(0 unexpected\)",
        output, re.MULTILINE,
    )
    if summary is None:
        return 1, 'FAIL: XCTest completion summary missing or invalid; exit 0 alone is insufficient.'
    executed, skipped = summary.group(1), summary.group(2)
    return 0, f'Verified XCTest completion: {executed} tests' + (f' ({skipped} skipped).' if skipped else '.')


def main():
    limit = silence_limit()
    capture_machine_state('before the run')
    events = Events()
    try:
        return run_tests(limit, events)
    finally:
        events.remove()


def run_tests(limit, events):
    # SwiftPM can propagate an XCTest child's early _exit(0) as success.
    # Require the outer suite summary; a completed individual class is not
    # proof that the remainder of the suite ran. Swift Testing's separate
    # zero-test footer must not mask the XCTest summary.
    child = subprocess.Popen(
        ['swift', 'test', *events.arguments(), *sys.argv[1:]],
        # #343: into a pipe XCTest writes in blocks, and the last line that comes names a test of long ago; with this
        # it writes each line at once (measured with Swift 6.4.4: a test hung after 60 quick ones is the last line).
        # The programs that the tests start read the preferred profile of the person (#554), and an empty one is none.
        env=dict(os.environ, SKIP_E2E='1', NSUnbufferedIO='YES', SAFARI_BROWSER_PROFILE=''),
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    passer = Passer(sys.stdout.fileno())
    passer.start()
    try:
        return run(child, limit, passer, events)
    except KeyboardInterrupt:
        child.terminate()
        child.wait()
        return 130


if __name__ == '__main__':
    # Everything is written by now. Python would try once more to write what a gone reader left behind, and end with 120.
    os._exit(main())
