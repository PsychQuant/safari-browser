#!/usr/bin/env python3
"""Run XCTest with evidence of suite completion, not only process exit (#141).

Also records the machine's state for a slow run (#274); that part is evidence only.
"""
import os
import re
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


def main():
    capture_machine_state('before the run')
    # SwiftPM can propagate an XCTest child's early _exit(0) as success.
    # Require the outer suite summary; a completed individual class is not
    # proof that the remainder of the suite ran. Swift Testing's separate
    # zero-test footer must not mask the XCTest summary.
    child = subprocess.Popen(
        ['swift', 'test', *sys.argv[1:]],
        env=dict(os.environ, SKIP_E2E='1'),
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    lines = []
    capture = None
    try:
        for line in child.stdout:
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
    except KeyboardInterrupt:
        child.terminate()
        child.wait()
        return 130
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
