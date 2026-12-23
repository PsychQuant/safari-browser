#!/usr/bin/env python3
"""#141: an exit-zero child without a completed suite is not a green run."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

RUNNER = Path(__file__).resolve().parents[1] / 'scripts/run-unit-tests.py'
COMPLETE = "Test Suite 'All tests' passed at 2026-09-12 01:00:00.\n\t Executed 12 tests, with 0 failures (0 unexpected) in 1.000 (1.001) seconds\n"

class UnitRunnerTests(unittest.TestCase):
    def run_fake(self, output, code=0, tools=None, environment=None):
        with tempfile.TemporaryDirectory() as tmp:
            fake = Path(tmp) / 'swift'
            fake.write_text('#!/usr/bin/env python3\nimport os,sys\nassert sys.argv[1] == "test"\nassert os.environ["SKIP_E2E"] == "1"\nprint('+repr(output)+')\nsys.exit('+str(code)+')\n')
            fake.chmod(0o755)
            # #274: stand-ins for the machine-state tools, found first on PATH.
            for name,script in (tools or {}).items():
                tool = Path(tmp) / name
                tool.write_text('#!/bin/sh\n'+script+'\n')
                tool.chmod(0o755)
            return subprocess.run(['python3',str(RUNNER)],env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],**(environment or {})),text=True,capture_output=True)

    def test_complete_suite_passes(self):
        self.assertEqual(self.run_fake(COMPLETE).returncode,0)

    def test_truncated_exit_zero_fails(self):
        result=self.run_fake("Test Suite 'All tests' started at date\nTest Case 'testOne' passed (0.001 seconds).")
        self.assertNotEqual(result.returncode,0)
        self.assertIn('completion',result.stderr)

    def test_subsuite_alone_cannot_prove_completion(self):
        self.assertNotEqual(self.run_fake(COMPLETE.replace('All tests','OneTests')).returncode,0)

    def test_nonzero_exit_overrides_completion(self):
        self.assertNotEqual(self.run_fake(COMPLETE,1).returncode,0)

    def test_zero_tests_fails(self):
        self.assertNotEqual(self.run_fake(COMPLETE.replace('12 tests','0 tests')).returncode,0)

    def test_failed_summary_fails_even_with_exit_zero(self):
        self.assertNotEqual(self.run_fake(COMPLETE.replace('0 failures','1 failures')).returncode,0)

    def test_selected_suite_is_complete(self):
        self.assertEqual(self.run_fake(COMPLETE.replace('All tests','Selected tests')).returncode,0)

    # #357: XCTest puts the skip count between `with` and the failure count.
    # A skipped test is not a failure, so these summaries are completion.
    def test_plural_skip_summary_passes(self):
        output=COMPLETE.replace('12 tests, with 0 failures','2407 tests, with 13 tests skipped and 0 failures')
        self.assertEqual(self.run_fake(output).returncode,0)

    def test_singular_skip_summary_passes(self):
        output=COMPLETE.replace('with 0 failures','with 1 test skipped and 0 failures')
        self.assertEqual(self.run_fake(output).returncode,0)

    def test_skipped_summary_with_a_failure_still_fails(self):
        # `10 failures` ends in `0 failures`: only the skip clause may be optional.
        for failures in ('1 failure','10 failures'):
            with self.subTest(failures=failures):
                output=COMPLETE.replace('with 0 failures','with 2 tests skipped and '+failures)
                self.assertNotEqual(self.run_fake(output).returncode,0)

    def test_success_line_shows_the_skip_count(self):
        result=self.run_fake(COMPLETE.replace('12 tests, with 0 failures','2407 tests, with 13 tests skipped and 0 failures'))
        self.assertIn('Verified XCTest completion: 2407 tests (13 skipped).',result.stdout)

    def test_all_skipped_summary_passes(self):
        # Maintainer's ruling on #357 (2026-11-09): a run where every test is skipped
        # is not a failure. Pinned here so a later change has to decide it again.
        output=COMPLETE.replace('12 tests, with 0 failures','13 tests, with 13 tests skipped and 0 failures')
        self.assertEqual(self.run_fake(output).returncode,0)

    def test_summaries_xctest_does_not_print_on_success_fail(self):
        for old,new in (('with 0 failures','with 0 tests skipped and 0 failures'),
                        ('(0 unexpected)','(3 unexpected)')):
            with self.subTest(new=new):
                self.assertNotEqual(self.run_fake(COMPLETE.replace(old,new)).returncode,0)

    def test_success_line_without_skips_is_unchanged(self):
        self.assertIn('Verified XCTest completion: 12 tests.\n',self.run_fake(COMPLETE).stdout)

    # #274: the machine-state capture is evidence for a slow run. It goes to
    # stderr and never changes the verdict or the stdout the caller reads.
    STATE_TOOLS = {'memory_pressure':'echo PRESSURE-OUTPUT','vm_stat':'echo VMSTAT-OUTPUT','sysctl':'echo "SYSCTL-OUTPUT $1"'}
    TIMED_OUT = "x.swift:1: error: -[S.A testA] : XCTAssertNil failed: \"Command timed out; earlier side effects may already have occurred.\"\n"

    def test_machine_state_is_captured_before_the_run(self):
        result=self.run_fake(COMPLETE,tools=self.STATE_TOOLS)
        self.assertEqual(result.returncode,0)
        self.assertEqual(result.stderr.count('machine state (before the run)'),1)
        for expected in ('load average','PRESSURE-OUTPUT','VMSTAT-OUTPUT','SYSCTL-OUTPUT vm.swapusage','reference spawn'):
            self.assertIn(expected,result.stderr)
        self.assertNotIn('machine state',result.stdout)
        self.assertIn('Verified XCTest completion: 12 tests.\n',result.stdout)

    def test_first_command_timeout_captures_machine_state_once_more(self):
        result=self.run_fake(self.TIMED_OUT*3+COMPLETE,tools=self.STATE_TOOLS)
        self.assertEqual(result.returncode,0)
        self.assertEqual(result.stderr.count('machine state (after the first "Command timed out")'),1)
        self.assertEqual(result.stderr.count('PRESSURE-OUTPUT'),2)
        self.assertEqual(result.stderr.count('reference spawn'),2)

    def test_no_command_timeout_means_no_second_capture(self):
        result=self.run_fake(COMPLETE,tools=self.STATE_TOOLS)
        self.assertNotIn('after the first',result.stderr)
        self.assertEqual(result.stderr.count('PRESSURE-OUTPUT'),1)

    def test_failing_or_missing_state_tools_do_not_change_the_verdict(self):
        broken={'memory_pressure':'exit 3','vm_stat':'printf "\\377\\376"; exit 1','sysctl':'kill -9 $$'}
        for tools in (broken,None):
            with self.subTest(tools=tools):
                passed=self.run_fake(self.TIMED_OUT+COMPLETE,tools=tools)
                self.assertEqual(passed.returncode,0)
                self.assertIn('Verified XCTest completion: 12 tests.\n',passed.stdout)
                failed=self.run_fake(self.TIMED_OUT+COMPLETE.replace('0 failures','1 failures'),tools=tools)
                self.assertNotEqual(failed.returncode,0)
                self.assertNotEqual(self.run_fake(self.TIMED_OUT+COMPLETE,1,tools=tools).returncode,0)

    def test_slowest_tests_are_listed_longest_first_even_when_the_run_fails(self):
        cases=("Test Case '-[S.A testFast]' passed (0.010 seconds).\n"
               "Test Case '-[S.A testSlowest]' failed (12.500 seconds).\n"
               "Test Case '-[S.A testMiddle]' passed (1.250 seconds).\n")
        for code in (0,1):
            with self.subTest(code=code):
                result=self.run_fake(cases+COMPLETE,code)
                listing=result.stderr[result.stderr.index('slowest tests'):]
                self.assertLess(listing.index('testSlowest'),listing.index('testMiddle'))
                self.assertLess(listing.index('testMiddle'),listing.index('testFast'))
                self.assertIn('12.500 s',listing)
                self.assertIn('failed',listing)
                self.assertNotIn('slowest tests',result.stdout)

    # #453: a test that never returns must not hold the run for ever.
    def test_a_run_that_says_nothing_is_ended_with_its_children(self):
        with tempfile.TemporaryDirectory() as tmp:
            children=Path(tmp)/'pids'
            fake=Path(tmp)/'swift'
            # As SwiftPM may do, the test process is in a group of its own; it keeps the output open and ignores SIGTERM.
            stuck=Path(tmp)/'stuck.py'
            stuck.write_text('import os,signal,sys,time\nsignal.signal(signal.SIGTERM,signal.SIG_IGN)\n'
                             'print("Test Case testStuck started.",flush=True)\n'
                             'open(sys.argv[1],"w").write(str(os.getpid()))\ntime.sleep(60)\n')
            fake.write_text('#!/usr/bin/env python3\nimport subprocess,sys\n'
                            f'subprocess.Popen([sys.executable,{str(stuck)!r},{str(children)!r}],start_new_session=True).wait()\n')
            fake.chmod(0o755)
            env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],UNIT_TEST_SILENCE_LIMIT='3')
            result=subprocess.run(['python3',str(RUNNER)],env=env,text=True,capture_output=True,timeout=100)
            self.assertNotEqual(result.returncode,0)
            self.assertIn('no output for 3 s',result.stderr)
            self.assertIn('testStuck',result.stderr)
            pid=int(children.read_text())
            state=subprocess.run(['/bin/ps','-o','stat=','-p',str(pid)],capture_output=True,text=True).stdout.strip()
            self.assertTrue(state=='' or state.startswith('Z'),state)

    def test_a_run_that_keeps_talking_is_not_ended(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake=Path(tmp)/'swift'
            fake.write_text('#!/usr/bin/env python3\nimport time\nfor _ in range(12):\n    print("line",flush=True); time.sleep(.5)\nprint('+repr(COMPLETE)+')\n')
            fake.chmod(0o755)
            env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],UNIT_TEST_SILENCE_LIMIT='5')
            result=subprocess.run(['python3',str(RUNNER)],env=env,text=True,capture_output=True,timeout=100)
            self.assertEqual(result.returncode,0,result.stderr)

    def test_a_limit_that_is_no_number_is_refused(self):
        for value in ('','x','0','-1','nan','inf'):
            with self.subTest(value=value):
                result=self.run_fake(COMPLETE,environment={'UNIT_TEST_SILENCE_LIMIT':value})
                self.assertEqual(result.returncode,2)
                self.assertIn('UNIT_TEST_SILENCE_LIMIT',result.stderr)
                self.assertNotIn('Test Suite',result.stdout)

if __name__=='__main__': unittest.main()
