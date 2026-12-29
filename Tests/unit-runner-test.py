#!/usr/bin/env python3
"""#141: an exit-zero child without a completed suite is not a green run."""
import contextlib
import faulthandler
import importlib.util
import io
import itertools
import json
import os
import re
from pathlib import Path
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import unittest.mock

RUNNER = Path(__file__).resolve().parents[1] / 'scripts/run-unit-tests.py'
COMPLETE = "Test Suite 'All tests' passed at 2026-09-12 01:00:00.\n\t Executed 12 tests, with 0 failures (0 unexpected) in 1.000 (1.001) seconds\n"

class UnitRunnerTests(unittest.TestCase):
    def setUp(self):
        # A test that waits for ever would hold `make test`; all tries of the longest one take less than 8 minutes.
        faulthandler.dump_traceback_later(900,exit=True)
        self.addCleanup(faulthandler.cancel_dump_traceback_later)
        # What a run that is ended keeps goes here, and not into the folder of whoever runs the tests.
        folder=tempfile.mkdtemp(); self.addCleanup(shutil.rmtree,folder)
        for patch in (unittest.mock.patch.dict(os.environ,TMPDIR=folder),unittest.mock.patch.object(tempfile,'tempdir',folder)):
            patch.start(); self.addCleanup(patch.stop)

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

    # #453: a test that never returns must not hold the run for ever. The limit includes the launch of the stand-ins, so a
    # run that was ended before they had started says nothing about the runner; a longer limit is tried then.
    def temporary(self):
        folder=tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree,folder)
        return folder

    def run_silent(self, stand_in):
        """`stand_in(pids, seconds)` is the code of a `swift` that writes a process id to `pids` once it is set up, and
        whose output stays open for `seconds`, longer than the runner may take."""
        for limit in (2, 15, 60):
            with tempfile.TemporaryDirectory() as tmp:
                pids=Path(tmp)/'pids'; seconds=3*limit+40
                fake=Path(tmp)/'swift'
                fake.write_text('#!/usr/bin/env python3\nimport os,signal,subprocess,sys,time\n'+stand_in(str(pids),seconds))
                fake.chmod(0o755)
                env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],UNIT_TEST_SILENCE_LIMIT=str(limit),TMPDIR=self.temporary())
                started=time.monotonic()
                result=subprocess.run(['python3',str(RUNNER)],env=env,text=True,capture_output=True)
                if pids.exists():
                    return result,int(pids.read_text()),limit,time.monotonic()-started<seconds
        self.fail('the stand-in did not start within 60 s')

    def assert_gone(self, pid):
        until=time.monotonic()+30
        while True:
            state=subprocess.run(['/bin/ps','-o','stat=','-p',str(pid)],capture_output=True,text=True).stdout.strip()
            if state=='' or state.startswith('Z'): return
            if time.monotonic()>until: break
            time.sleep(.1)
        os.kill(pid,signal.SIGKILL)
        self.fail(f'process {pid} still runs: {state}')

    # spectra-scenario: unit-tests / A test never returns / a test process in a group of its own
    def test_a_run_that_says_nothing_is_ended_with_its_children(self):
        # As SwiftPM may do, the test process is in a group of its own; it keeps the output open and ignores SIGTERM.
        # Another process is between it and `swift`.
        def stand_in(pids,seconds):
            stuck=('import os,signal,sys,time\nsignal.signal(signal.SIGTERM,signal.SIG_IGN)\n'
                   'print("Test Case testStuck started.\\nHALF",end="",flush=True)\n'
                   'open(sys.argv[1]+".new","w").write(str(os.getpid()))\nos.rename(sys.argv[1]+".new",sys.argv[1])\n'
                   f'time.sleep({seconds})\n')
            between=f'import subprocess,sys\nsubprocess.Popen([sys.executable,"-c",{stuck!r},{pids!r}],start_new_session=True).wait()\n'
            return f'subprocess.Popen([sys.executable,"-c",{between!r}]).wait()\n'
        result,pid,limit,_=self.run_silent(stand_in)
        self.assertEqual(result.returncode,1)
        self.assertIn(f'no output for {limit} s',result.stderr)
        self.assertIn('Test Case testStuck started.\nHALF',result.stderr)
        self.assertIn('Test Case testStuck started.\nHALF',result.stdout)
        self.assert_gone(pid)

    # spectra-scenario: unit-tests / A test never returns / which test it was
    def test_a_run_that_hangs_names_the_tests_that_did_not_end(self):
        def case(name,rest): return f"Test Case '-[T.A {name}]' {rest}.\n"
        done=''.join(case(f'test{end}','started')+case(f'test{end}',f'{end} (0.001 seconds)') for end in ('passed','failed','skipped'))
        # The events are as Swift 6.4.4 writes them. Its lines for people are looked at no more, whatever they say (#538).
        def event(kind,test,**more): return {'kind':'event','payload':{'instant':{'absolute':1.5},'kind':kind,'messages':[],**({'testID':test} if test else {}),**more},'version':'6.4.0'}
        def known(*tests): return [{'kind':'test','payload':{'id':test,'kind':'function' if '(' in test else 'suite','name':test},'version':'6.4.0'} for test in tests]
        S,hang,other,each='P.S','P.S/hang()/T.swift:8:4','P.S/other()/T.swift:5:4','P.each(n:)/T.swift:6:4'
        both=[*known(S,hang,other,each),event('runStarted',None),event('testStarted',S)]
        over=[event('testStarted',other),event('issueRecorded',other,issue={'isKnown':False}),event('testEnded',other)]
        words='◇ Test hang() started.\n✘ Test other() recorded an issue at T.swift:5:4: Caught error: first\n◇ Test err() started.\n✔ Test hang() passed after 0.001 seconds.\n↳ ◇ Test b() started.\n'
        for written,said,*events in (
            (done+words,f'These tests had started and not ended: {hang}.',*both,event('testStarted',hang),*over),
            (words,'No test was running.',*both,*over,event('testEnded',S),event('runEnded',None)),
            (words,'No test was running.'),
            (case('testHung','started')+words,f'These tests had started and not ended: -[T.A testHung], {hang}.',*both,event('testStarted',hang)),
            (words,f'These tests had started and not ended: {each}.',*both,event('testStarted',each),event('testCaseStarted',each),event('testCaseEnded',each)),
            (words,'No test was running.',*both,event('testStarted',hang),event('testCancelled',hang),event('testEnded',hang),event('testSkipped',other)),
            (words,f'These tests had started and not ended: {hang}, {other}.',*both,event('testStarted',hang),event('testStarted',other),{'cut':json.dumps(event('testEnded',hang))[:-9]}),
            (done+case('testHung','started'),'These tests had started and not ended: -[T.A testHung].'),
            (done+'some output'+case('testHung','started'),'These tests had started and not ended: -[T.A testHung].'),
            (case('testHung','started')+case('testTwo','started'),'These tests had started and not ended: -[T.A testHung], -[T.A testTwo].'),
            (case('testAgain','started')+case('testAgain','passed (0.001 seconds)')+case('testAgain','started'),'These tests had started and not ended: -[T.A testAgain].'),
            # The line is far behind the last ones that are shown.
            (case('testHung','started')+'a line\n'*200,'These tests had started and not ended: -[T.A testHung].'),
            # The line has no end yet.
            (case('testHung','started').rstrip('\n'),'These tests had started and not ended: -[T.A testHung].'),
            (done,'No test was running.'),
            ('','No test was running.'),
        ):
            with self.subTest(written=written):
                text=''.join(event.get('cut') or json.dumps(event)+'\n' for event in events)
                result,pid,_,_=self.run_silent(lambda pids,seconds:
                    (f'open(sys.argv[sys.argv.index("--event-stream-output-path")+1],"w").write({text!r})\n' if events else '')+
                    f'print({written!r},end="",flush=True)\nopen({pids!r}+".new","w").write(str(os.getpid()))\nos.rename({pids!r}+".new",{pids!r})\ntime.sleep({seconds})\n')
                self.assertEqual(result.returncode,1)
                self.assertIn(said,result.stderr)
                self.assert_gone(pid)
                # What a filter behind `make test` threw away is still there.
                kept=self.output_kept(result.stderr)
                self.assertEqual(kept.read_text(),written)
                self.assertEqual(kept.stat().st_mode&0o777,0o600)

    def look(self, limit=600, sample=None, name='xctest', late='', most=None, runner=None, status=1):
        """What the runner says about a `swift` that waits for a test process, which waits for a process of its own. When
        a file `late` is there, `swift` writes that its test has ended, and takes the file away."""
        runner=runner or self.runner(); runner.LOOK_LIMIT=limit; runner.SAMPLE=sample or runner.SAMPLE; self.kept=self.temporary()
        runner.MOST_STACKS=most or runner.MOST_STACKS
        swift=(f'import os,subprocess,time\nprint("Test Case \'-[T.A testSlow]\' started.",flush=True)\n'
               f"child=subprocess.Popen([{name!r},'-c','sleep 300; :'],executable='/bin/sh')\n"
               f'while child.poll() is None:\n    if os.path.exists({late!r}): print("Test Case \'-[T.A testSlow]\' passed (3.000 seconds).\\nLATE",end="",flush=True); os.remove({late!r})\n'
               '    time.sleep(.05)\n')
        child=subprocess.Popen([runner.sys.executable,'-c',swift],stdout=subprocess.PIPE)
        passed_on=Path(self.temporary())/'output'
        passer=runner.Passer(os.open(passed_on,os.O_WRONLY|os.O_CREAT)); passer.start()
        try:
            until=time.monotonic()+60
            while len(tree:=runner.below([child.pid],runner.processes()))<3 and time.monotonic()<until: time.sleep(.05)
            self.assertEqual(len(tree),3); self.tree=tree
            with unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said, \
                 unittest.mock.patch.object(runner.tempfile,'tempdir',self.kept):
                self.said=said
                self.assertEqual(runner.run(child,1,passer),status)
            self.assertEqual(child.wait(timeout=60),-signal.SIGKILL)
            for pid in tree[1:]: self.assert_gone(pid)
            self.assertIn('FAIL: no output for 1 s',said.getvalue())
            self.assertEqual(self.output_kept(said.getvalue()).read_text(),passed_on.read_text())
            return tree,said.getvalue()
        finally: child.kill(); child.wait(); child.stdout.close(); os.close(passer.descriptor)

    def stand_in(self, text):
        """A program in the place of `sample`; `$1` is the number of the process."""
        path=Path(self.temporary())/'sample'; path.write_text('#!/bin/sh\n'+text); path.chmod(0o755)
        return str(path)

    def stacks(self, said):
        kept=Path(re.search(r'The call stacks of the test process and of those below it are in (\S+)\.\n',said)[1])
        self.assertEqual(kept.stat().st_mode&0o777,0o600)
        self.assertEqual(sorted(os.listdir(self.kept)),sorted([kept.name,self.output_kept(said).name]),'nothing else is left behind')
        return kept.read_text()

    # spectra-scenario: unit-tests / A test never returns / what its processes were doing
    def test_a_run_that_hangs_leaves_what_it_was_doing(self):
        for name in ('xctest','swiftpm-testing-helper'):
            with self.subTest(name=name):
                tree,said=self.look(name=name)
                listed=re.search(r'Its processes \(number, parent, running for, command\):\n((?:  .*\n){3})',said)[1]
                for pid,parent in zip(tree[1:],tree): self.assertRegex(listed,rf'(?m)^ +{pid} +{parent} +[\d:]+ ')
                self.assertIn('sleep 300',listed)
                # The first command is a whole script, and is cut off.
                self.assertRegex(listed.splitlines()[0],r'^  .{200}…$'); self.assertNotIn('…',listed.splitlines()[1])
                stacks=self.stacks(said)
                self.assertEqual(re.findall(r'(?m)^Analysis of sampling .*\(pid (\d+)\)',stacks),[str(pid) for pid in tree[1:]])
                self.assertIn('Call graph:',stacks)
                self.assertNotIn('could not all be read',said); self.assertNotIn('It wrote more',said)
                self.assertIn('not ended: -[T.A testSlow].',said)

    # spectra-scenario: unit-tests / A test never returns / the call stacks cannot be read
    def test_a_run_is_ended_without_the_call_stacks(self):
        for sample,why in (('/usr/bin/false',r'no call stack of (\d+) \(/usr/bin/false gave none\), (\d+) \(/usr/bin/false gave none\)'),
                           ('/nonexistent/sample',r'no call stack of (\d+) \(/nonexistent/sample: No such file or directory\), (\d+) \(/nonexistent/sample: No such file or directory\)\.'),
                           ('exec sleep 300',r'no call stack of (\d+) \(not in \d+ s\), (\d+) \(not in \d+ s\)\.')):
            with self.subTest(sample=sample):
                slow=sample.startswith('exec')
                if slow: sample=self.stand_in(f'echo $$ >> "$0.pids"; {sample}\n')
                pids=Path(sample+'.pids')
                for limit in (6,30,120) if slow else (600,):  # a busy machine needs a part of it for the list, and for the stand-in to write
                    tree,said=self.look(limit,sample)
                    found=re.search('What its processes were doing could not all be read: '+why,said)
                    if found and (not slow or pids.exists()): break
                for pid in pids.read_text().split() if slow else []: self.assert_gone(int(pid))
                self.assertEqual([int(pid) for pid in found.groups()],tree[1:],said)
                self.assertIn("The last lines:\nTest Case '-[T.A testSlow]' started.",said)

    # spectra-scenario: unit-tests / A test never returns / more processes than are read
    def test_no_more_call_stacks_are_read_than_that(self):
        tree,said=self.look(sample=self.stand_in('echo "stack of $1" > "$5"\n'),most=1)
        self.assertEqual(self.stacks(said),f'stack of {tree[1]}\n\n')
        self.assertIn(f'no call stack of {tree[2]} (only 1 are read).',said)
        self.assertEqual((self.runner().MOST_STACKS,self.runner().LOOK_LIMIT),(8,60))

    # spectra-scenario: unit-tests / A test never returns / nothing could be looked at
    def test_what_cannot_be_looked_at_is_said_and_the_run_is_ended(self):
        runner=self.runner(); folder=tempfile.mkdtemp
        def none(*a,**k):
            if tempfile.tempdir!=self.kept: return folder(*a,**k)   # not the one of the look
            raise OSError(28,'No space left on device')
        for what,spoil in (('no thread',unittest.mock.patch.object(runner.Look,'start',side_effect=RuntimeError("can't start new thread"))),
                           ('no list',unittest.mock.patch.object(runner.Look,'ps',side_effect=ValueError('ps says nothing about them'))),
                           ('no folder',unittest.mock.patch.object(runner.tempfile,'mkdtemp',none))):
            with self.subTest(what=what), spoil:
                _,said=self.look(runner=runner)
                self.assertRegex(said,"could not all be read: .*(can't start new thread|ps says nothing about them|No space left on device)")
                self.assertNotIn('not in',said)
                self.assertEqual('(not read)' in said,what=='no folder')

    # spectra-scenario: unit-tests / A test never returns / the processes cannot be listed, and swift ends
    def test_processes_that_nobody_could_list_are_said(self):
        runner=self.runner(); child=subprocess.Popen(['/bin/sleep','300']); processes=runner.processes
        def gone(*_):
            child.kill(); child.wait(); raise ValueError('the list of processes is not complete')
        passer=runner.Passer(os.open(os.devnull,os.O_WRONLY)); passer.start()
        with unittest.mock.patch.object(runner,'processes',side_effect=lambda *a: gone() if child.poll() is None else processes(*a)), \
             unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said, unittest.mock.patch.object(runner.tempfile,'tempdir',self.temporary()):
            self.assertEqual(runner.end_run(child,'no output for 1 s',['one\n'],'',passer),1)
        os.close(passer.descriptor)
        self.assertIn('FAIL: no output for 1 s. The processes could not be listed, so some of them may still run.',said.getvalue())

    # spectra-scenario: unit-tests / A test never returns / Ctrl-C while the call stacks are read
    def test_a_run_that_is_interrupted_meanwhile_is_ended_as_any_other(self):
        """Ctrl-C while the second stack is read. The test ends before that, and writes something."""
        before=signal.signal(signal.SIGINT,signal.default_int_handler); self.addCleanup(signal.signal,signal.SIGINT,before)  # a job in the background ignores it
        for swift_ends_too in (False,True):  # a terminal sends it to every process of the group
            with self.subTest(swift_ends_too=swift_ends_too):
                late=Path(self.temporary())/'late'; ends='kill -9 $(/bin/ps -o ppid= -p $1)' if swift_ends_too else ':'
                sample=self.stand_in(f'echo $$ >> "$0.pids"\ncase "$(/bin/ps -o comm= -p $1)" in *xctest) {ends} ;; esac\n'
                                     f'if [ ! -e "$0.one" ]; then touch "$0.one"; echo "stack of $1" > "$5"; exit; fi\n'
                                     f'touch {late}; while [ -e {late} ] && [ -z "{1 if swift_ends_too else ""}" ]; do sleep .05; done\nsleep .3; kill -INT {os.getpid()}; exec sleep 300\n')
                tree,said=self.look(sample=sample,late=str(late),status=130)
                self.assertRegex(said,rf'could not all be read: no call stack of {tree[2]} \(interrupted\); interrupted\.')
                self.assertEqual(self.stacks(said),f'stack of {tree[1]}\n\n')
                self.assertIn('not ended: -[T.A testSlow].' if swift_ends_too else 'No test was running.',said)
                self.assertEqual(self.output_kept(said).read_text().endswith('LATE'),not swift_ends_too)
                self.assertEqual(len(os.listdir(self.kept)),2,'the output and the stacks, and no folder')
                started=Path(sample+'.pids').read_text().split(); self.assertEqual(len(started),2)
                for pid in started: self.assert_gone(int(pid))

    # spectra-scenario: unit-tests / A test never returns / Ctrl-C, and the processes cannot be listed
    def test_an_interrupted_run_says_what_may_still_run(self):
        runner=self.runner(); child=subprocess.Popen(['/bin/sleep','300']); self.addCleanup(child.kill)
        passer=runner.Passer(os.open(os.devnull,os.O_WRONLY)); passer.start()
        with unittest.mock.patch.object(runner,'processes',side_effect=ValueError('the list of processes is not complete')), \
             unittest.mock.patch.object(runner.Look,'wait',side_effect=[KeyboardInterrupt,None]), \
             unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said, unittest.mock.patch.object(runner.tempfile,'tempdir',self.temporary()):
            self.assertEqual(runner.end_run(child,'no output for 1 s',['one\n'],'',passer),130)
        os.close(passer.descriptor)
        self.assertIn('The processes could not be listed, so some of them may still run.',said.getvalue())

    # spectra-scenario: unit-tests / A test never returns / Ctrl-C, and nobody reads the output
    def test_an_interrupted_run_does_not_wait_for_a_reader(self):
        """The reader keeps the pipe open and does not read. Ctrl-C comes before the thread of the look has begun."""
        runner=self.runner(); child=subprocess.Popen(['/bin/sleep','300']); self.addCleanup(child.kill)
        reads,writes=os.pipe(); self.addCleanup(os.close,writes)
        os.set_blocking(writes,False)
        for size in (65536,1):  # to the last byte
            with self.assertRaises(BlockingIOError):
                while True: os.write(writes,b'x'*size)
        os.set_blocking(writes,True)
        passer=runner.Passer(writes); passer.lines.put('one\n'); passer.start(); self.addCleanup(passer.join); self.addCleanup(os.close,reads)
        with unittest.mock.patch.object(runner.Look,'start',side_effect=KeyboardInterrupt), \
             unittest.mock.patch.object(runner,'GRACE',.2), \
             unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said, unittest.mock.patch.object(runner.tempfile,'tempdir',self.temporary()):
            status=[]; ends=threading.Thread(target=lambda: status.append(runner.end_run(child,'no output for 1 s',['one\n'],'',passer)),daemon=True)
            ends.start(); ends.join(60)
            self.assertEqual(status,[130]); self.assertTrue(passer.is_alive(),'the output is still not read')
        self.assertIn('The whole output is in ',said.getvalue())

    # spectra-scenario: unit-tests / A test never returns / Ctrl-C while the call stacks are cleaned up
    def test_an_interrupt_while_it_cleans_up_ends_the_run_too(self):
        """Ctrl-C comes before the program that reads a call stack is ended, or before the folder is deleted."""
        for place in ('poll','rmtree'):
            with self.subTest(place=place):
                runner=self.runner(); child=subprocess.Popen(['/bin/sleep','300']); self.addCleanup(child.kill)
                sampler=subprocess.Popen(['/bin/sleep','300']); self.addCleanup(sampler.kill); folder=self.temporary(); delete=shutil.rmtree
                passer=runner.Passer(os.open(os.devnull,os.O_WRONLY)); passer.start(); self.addCleanup(os.close,passer.descriptor)
                def read(look): look.sample=sampler
                once=lambda real: unittest.mock.Mock(side_effect=itertools.chain([KeyboardInterrupt],itertools.repeat(unittest.mock.DEFAULT)),wraps=real)
                patch=unittest.mock.patch.object(*((sampler,'poll',once(sampler.poll)) if place=='poll' else (runner.shutil,'rmtree',once(delete))))
                with unittest.mock.patch.object(runner.Look,'read',read), patch, \
                     unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said, unittest.mock.patch.object(runner.tempfile,'tempdir',folder):
                    self.assertEqual(runner.end_run(child,'no output for 1 s',['one\n'],'',passer),130)
                self.assertEqual(child.wait(timeout=60),-signal.SIGKILL); self.assertEqual(sampler.wait(timeout=60),-signal.SIGKILL)
                self.assertIn('The whole output is in ',said.getvalue()); self.assertEqual([p for p in Path(folder).iterdir() if p.is_dir()],[],'no folder is left')

    # spectra-scenario: unit-tests / A test never returns / one of the call stacks cannot be read
    def test_the_call_stacks_that_could_be_read_are_kept(self):
        for place,name in ((1,'xctest'),(2,'sleep')):
            for body,why in (('exit 255','gave none'),('echo $$ > "$0.pid"; exec sleep 300','not in')):
                with self.subTest(name=name,body=body):
                    for limit in (6,30,120):  # half of it has to be enough for the stand-in to write a line
                        sample=self.stand_in(f'case "$(/bin/ps -o comm= -p $1)" in *{name}) {body};; esac\necho "stack of $1" > "$5"\n')
                        tree,said=self.look(limit,sample)
                        if 'The call stacks' in said and (why=='gave none' or Path(sample+'.pid').exists()): break
                    self.assertEqual(self.stacks(said),f'stack of {tree[3-place]}\n\n')
                    self.assertRegex(said,rf'What its processes were doing could not all be read: no call stack of {tree[place]} \([^)]*{why}[^)]*\)\.')
                    if why=='not in': self.assert_gone(int(Path(sample+'.pid').read_text()))

    # spectra-scenario: unit-tests / A test never returns / swift ends while the call stacks are read
    def test_the_processes_are_ended_also_when_swift_ends_first(self):
        # `look` sees that all of them are gone.
        _,said=self.look(sample=self.stand_in('parent=$(/bin/ps -o ppid= -p $1)\ncase "$(/bin/ps -o comm= -p $1)" in *xctest) kill -9 $parent; while kill -0 $parent 2>/dev/null && [ "$(/bin/ps -o stat= -p $parent)" != Z ] && ! /bin/ps -o stat= -p $parent | grep -q Z; do sleep .05; done;; esac\necho "stack of $1" > "$5"\n'))
        self.assertNotIn('may still run',said)

    # spectra-scenario: unit-tests / A test never returns / a number that is another process's by now
    def test_a_process_of_another_run_with_the_same_number_is_left_alone(self):
        runner=self.runner(); child=subprocess.Popen(['/usr/bin/true']); child.wait()
        for same in (False,True):
            with self.subTest(same=same):
                other=subprocess.Popen(['/bin/sleep','300'])
                try:
                    begun=runner.processes()[other.pid][1]
                    self.assertTrue(runner.end_processes(child,{child.pid:begun,other.pid:begun if same else 'Sat Dec 26 00:00:00 2020'}))
                    if same: self.assertEqual(other.wait(timeout=60),-signal.SIGKILL)
                    else: time.sleep(.5); self.assertIsNone(other.poll())
                finally: other.kill(); other.wait()

    # spectra-scenario: unit-tests / A test never returns / it writes while the call stacks are read
    def test_what_is_written_while_the_call_stacks_are_read_is_kept(self):
        late=str(Path(self.temporary())/'late')
        _,said=self.look(sample=self.stand_in(f'case "$(/bin/ps -o comm= -p $1)" in *xctest) touch {late}; while [ -e {late} ]; do sleep .05; done;; esac\necho "stack of $1" > "$5"\n'),late=late)
        self.assertTrue(self.output_kept(said).read_text().endswith("' passed (3.000 seconds).\nLATE"))
        self.assertIn('It wrote more while this was read.',said); self.assertIn('No test was running.',said)

    # spectra-scenario: unit-tests / A test never returns / the output cannot be kept
    def test_an_output_that_cannot_be_kept_is_said(self):
        full=OSError(28,'No space left on device')
        class Full:
            def __init__(self,descriptor,mode): self.file=open(descriptor,mode)
            def __enter__(self): return self
            def __exit__(self,*_): self.file.close()
            def write(self,data): self.file.write(data[:2]); raise full
        def no_file(runner): return unittest.mock.patch.object(runner.tempfile,'mkstemp',side_effect=full)
        def no_room(runner): return unittest.mock.patch.object(runner,'open',Full,create=True)
        for spoil in (no_file,no_room):
            with self.subTest(spoil=spoil.__name__):
                status,said=self.end(spoil=spoil)
                self.assertEqual(status,-signal.SIGKILL)
                self.assertIn('FAIL: no output for 0.1 s',said)
                self.assertIn('The whole output could not be kept ([Errno 28] No space left on device).',said)
                self.assertIn('The last lines:\none',said)
                self.assertEqual(os.listdir(self.kept),[],'a part of the output is not left behind')

    # spectra-scenario: unit-tests / A test never returns / each line is written at once
    def test_the_tests_are_told_not_to_hold_their_lines_back(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake=Path(tmp)/'swift'
            fake.write_text(f'#!/usr/bin/env python3\nimport os\nprint("told",os.environ.get("NSUnbufferedIO"))\nprint({COMPLETE!r})\n')
            fake.chmod(0o755)
            env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH']); env.pop('NSUnbufferedIO',None)
            self.assertIn('told YES\n',subprocess.run(['python3',str(RUNNER)],env=env,text=True,capture_output=True).stdout)

    # spectra-scenario: unit-tests / A test never returns / the file with the events
    def test_the_tests_are_told_where_to_write_their_events(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake=Path(tmp)/'swift'
            fake.write_text(f'#!/usr/bin/env python3\nimport os,sys\nprint("told",sys.argv[1:])\nprint("mode",oct(os.stat(os.path.dirname(sys.argv[3])).st_mode&0o777))\nopen(sys.argv[3],"w")\nprint({COMPLETE!r})\n')
            fake.chmod(0o755)
            env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],TMPDIR=self.temporary())
            said=subprocess.run(['python3',str(RUNNER),'--filter','A'],env=env,text=True,capture_output=True)
            self.assertEqual(said.returncode,0,said.stderr)
            self.assertRegex(said.stdout,r"(?m)^told \['test', '--event-stream-output-path', '[^']+', '--filter', 'A'\]$")
            self.assertIn('mode 0o700\n',said.stdout)
            self.assertEqual(os.listdir(env['TMPDIR']),[],'nothing is left behind')
            fake.unlink(); env['PATH']=tmp
            subprocess.run([sys.executable,str(RUNNER)],env=env,text=True,capture_output=True)
            self.assertEqual(os.listdir(env['TMPDIR']),[],'also when swift cannot be started')

    # spectra-scenario: unit-tests / A test never returns / no room for the events
    def test_the_tests_run_without_their_events_when_there_is_no_room(self):
        runner=self.runner(); told=[]
        class Told(Exception): pass
        def start(command,**_): told.extend(command); raise Told
        with unittest.mock.patch.object(runner.tempfile,'mkdtemp',side_effect=OSError(28,'No space left on device')), \
             unittest.mock.patch.object(runner.subprocess,'Popen',start), unittest.mock.patch.object(runner,'capture_machine_state'), \
             unittest.mock.patch.object(runner.sys,'argv',['run-unit-tests.py','--filter','A']), \
             unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as noted:
            with self.assertRaises(Told): runner.main()
        self.assertEqual(told,['swift','test','--filter','A']); self.assertIn('No space left on device',noted.getvalue())

    # spectra-scenario: unit-tests / A test never returns / a process that left the tree holds the output
    def test_a_process_outside_the_tree_cannot_hold_the_run(self):
        # What it writes does not make it a part of the run.
        for body in ('', 'print("still here",flush=True); '):
            with self.subTest(body=body): self.leave_a_process(body)

    def leave_a_process(self, body):
        def stand_in(pids,seconds):
            left=f'import time\nfor _ in range({seconds*2}): {body}time.sleep(.5)\n'
            return ('print("Test Case testLeft started.",flush=True)\n'
                    f'child=subprocess.Popen([sys.executable,"-c",{left!r}],start_new_session=True)\n'
                    f'open({pids!r}+".new","w").write(str(child.pid))\nos.rename({pids!r}+".new",{pids!r})\nos._exit(0)\n')
        result,pid,_,in_time=self.run_silent(stand_in)
        try: os.kill(pid,signal.SIGKILL)
        except ProcessLookupError: pass
        self.assertTrue(in_time,'the run ended only with the process that held its output, or the machine was too slow for this test')
        self.assertEqual(result.returncode,1)
        self.assertIn('still holds its output',result.stderr)

    def output_kept(self, said): return Path(re.search(r'The whole output is in (\S+)\.\n',said)[1])

    def runner(self):
        spec=importlib.util.spec_from_file_location('run_unit_tests',RUNNER)
        runner=importlib.util.module_from_spec(spec); spec.loader.exec_module(runner)
        return runner

    def end(self, tree=None, stderr=None, spoil=lambda runner: contextlib.nullcontext(), lines=('one\n',)):
        """What the runner does with a `swift` that hangs, in this process: (its exit status, what was written)."""
        runner=self.runner(); written=stderr or io.StringIO(); self.kept=self.temporary()
        child=subprocess.Popen(['/bin/sleep','300'],stdout=subprocess.PIPE)
        passer=runner.Passer(os.open(os.devnull,os.O_WRONLY)); passer.start()
        try:
            why,rest=runner.follow(child,.1,lambda _:None)
            real=subprocess.run
            with unittest.mock.patch.object(runner.sys,'stderr',written), \
                 unittest.mock.patch.object(runner.tempfile,'tempdir',self.kept), spoil(runner), \
                 unittest.mock.patch.object(runner.subprocess,'run',lambda command,**k: real(tree or command,**k)):
                self.assertEqual(runner.end_run(child,why,list(lines),rest,passer),1)
            return child.wait(timeout=60),None if stderr else written.getvalue()
        finally: child.kill(); child.wait(); child.stdout.close(); os.close(passer.descriptor)

    def test_the_run_is_ended_when_its_reason_cannot_be_written(self):
        class Closed:
            def write(self,_): raise BrokenPipeError()
            def flush(self): raise BrokenPipeError()
        self.assertEqual(self.end(stderr=Closed())[0],-signal.SIGKILL)

    # spectra-scenario: unit-tests / The processes cannot be listed / ps fails
    def test_processes_that_cannot_be_listed_are_mentioned(self):
        full='/bin/ps -axo pid=,ppid=,lstart=; exit 1'  # the whole list, but `ps` says that it failed
        for tree in (['/usr/bin/false'],['/usr/bin/true'],['/bin/echo','no list'],['/nonexistent/ps'],['/bin/sh','-c',full]):
            with self.subTest(tree=tree):
                code,text=self.end(tree=tree)
                self.assertEqual(code,-signal.SIGKILL)
                self.assertIn('some of them may still run',text)
        self.assertNotIn('may still run',self.end()[1])

    def test_the_last_five_lines_are_shown(self):
        said=self.end(lines=[f'line {n}\n' for n in range(1,8)])[1]
        self.assertTrue(said.endswith('The last lines:\nline 3\nline 4\nline 5\nline 6\nline 7\n'),said)

    def test_what_the_runner_says_waits_for_a_reader(self):
        # A pipe that does not block and is full: the words are the only thing that tells why the run was ended.
        runner=self.runner(); read,write=os.pipe(); os.set_blocking(write,False)
        try:
            filled=0
            with contextlib.suppress(BlockingIOError):
                while True: filled+=os.write(write,b'.'*4096)
            with os.fdopen(os.dup(write),'w') as stderr,unittest.mock.patch.object(runner.sys,'stderr',stderr):
                speaker=threading.Thread(target=runner.say,args=('why \u00e9',),daemon=True); speaker.start()
                speaker.join(.3); self.assertTrue(speaker.is_alive(),'it does not wait')
                got=b''
                while len(got)<filled+len('why \u00e9\n'.encode()): got+=os.read(read,65536)
                speaker.join(10); self.assertFalse(speaker.is_alive())
            self.assertEqual(got[filled:].decode(),'why \u00e9\n')
        finally: os.close(read); os.close(write)

    # spectra-scenario: unit-tests / A test never returns / the time for the output to end
    def test_the_output_of_an_ended_run_has_15_seconds(self):
        # A clock that goes 2 s further each time it is read; only the numbers of the runner are left to decide.
        for limit,expected in ((1800,15),(6,6)):
            with self.subTest(limit=limit):
                runner=self.runner(); runner.PAUSE=.01; times=[]
                read,write=os.pipe()
                child=subprocess.Popen(['/usr/bin/true']); child.wait(); child.stdout=os.fdopen(read,'rb')
                def now():
                    if len(times)>500: raise AssertionError('the runner does not end the run')
                    times.append(2*len(times)); return times[-1]
                try:
                    with unittest.mock.patch.object(runner.time,'monotonic',now): why,_=runner.follow(child,limit,None)
                finally:
                    os.close(write)
                    for thread in threading.enumerate():
                        if isinstance(thread,runner.Output): thread.join(10)
                    child.stdout.close()
                self.assertIn(f'after {expected} s',why)
                self.assertGreaterEqual(times[-1],expected); self.assertLess(times[-1],expected+12)

    # spectra-scenario: unit-tests / What is read / other bytes and line ends
    def test_other_bytes_and_line_ends_do_not_decide(self):
        latin={'LC_ALL':'en_US.ISO8859-1','PYTHONIOENCODING':'latin-1'}  # what the runner writes is not for it to encode
        for before,locale in [(before,locale) for before in (b'\xff\xfe',b'50%\r',b'one\r\n','é中'.encode()+b'\r\n') for locale in ({},latin)]:
            with self.subTest(before=before,locale=locale), tempfile.TemporaryDirectory() as tmp:
                fake=Path(tmp)/'swift'
                code=before+(b'\n' if before==b'\xff\xfe' else b'')+COMPLETE.replace('\n','\r\n' if before.endswith(b'\n') else '\n').encode()
                fake.write_text(f'#!/usr/bin/env python3\nimport os\nfor byte in {code!r}: os.write(1,bytes([byte]))\n')
                fake.chmod(0o755)
                result=subprocess.run(['python3',str(RUNNER)],env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],**locale),capture_output=True)
                self.assertEqual(result.returncode,0,result.stderr)
                self.assertNotIn(b'\r',result.stdout)
                self.assertIn(before.rstrip(b'\r\n')+b'\n'+COMPLETE.encode()[:20],result.stdout)
                self.assertIn(b'Verified',result.stdout)

    # spectra-scenario: unit-tests / A long run that keeps writing / its output is read late
    def test_a_reader_that_is_late_does_not_fail_the_run(self):
        # More than a pipe holds, written at once by a `swift` that then ends; nobody reads until long after the limit.
        for limit in (3, 20, 60):
            with tempfile.TemporaryDirectory() as tmp:
                fake,done=Path(tmp)/'swift',Path(tmp)/'done'
                fake.write_text(f'#!/usr/bin/env python3\nfor _ in range(3000): print("x"*70)\nprint({COMPLETE!r},flush=True)\nopen({str(done)!r},"w").close()\n')
                fake.chmod(0o755)
                env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],UNIT_TEST_SILENCE_LIMIT=str(limit),TMPDIR=tmp)
                with open(Path(tmp)/'errors','w+') as errors:
                    child=subprocess.Popen(['python3',str(RUNNER)],env=env,text=True,stdout=subprocess.PIPE,stderr=errors)
                    until=time.monotonic()+limit+30
                    while not done.exists() and child.poll() is None and time.monotonic()<until: time.sleep(.05)
                    time.sleep(max(limit,15)+2)
                    some=child.stdout.read(100_000)  # it goes on, learns that `swift` has ended, and is held up again
                    time.sleep(min(limit,15)+2)
                    output=some+child.communicate()[0]; errors.seek(0); said=errors.read()
            if child.returncode==0:
                self.assertEqual(output.count('x'*70),3000)
                self.assertIn('Verified XCTest completion: 12 tests.',output)
                return
        self.fail(said)

    # spectra-scenario: unit-tests / A test never returns / it closed its output
    def test_a_swift_that_closes_its_output_and_hangs_is_ended(self):
        result,pid,limit,in_time=self.run_silent(lambda pids,seconds:
            f'open({pids!r}+".new","w").write(str(os.getpid()))\nos.rename({pids!r}+".new",{pids!r})\nos.close(1); os.close(2); time.sleep({seconds})\n')
        self.assertTrue(in_time,'the run ended only with swift, or the machine was too slow for this test')
        self.assertEqual(result.returncode,1)
        self.assertIn(f'did not end for {limit} s',result.stderr)
        self.assert_gone(pid)

    # spectra-scenario: unit-tests / A test never returns / nobody reads the runner
    def test_a_run_that_hangs_is_ended_also_when_nobody_reads(self):
        # More than a pipe holds, and then nothing; the output of the runner is read only once the run is gone.
        for limit in (2, 15, 60):
            with tempfile.TemporaryDirectory() as tmp:
                fake,pids=Path(tmp)/'swift',Path(tmp)/'pids'
                fake.write_text(f'#!/usr/bin/env python3\nimport os,time\nopen({str(pids)!r}+".new","w").write(str(os.getpid()))\nos.rename({str(pids)!r}+".new",{str(pids)!r})\nfor _ in range(3000): print("x"*70,flush=True)\ntime.sleep({3*limit+300})\n')
                fake.chmod(0o755)
                env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],UNIT_TEST_SILENCE_LIMIT=str(limit),TMPDIR=tmp)
                child=subprocess.Popen(['python3',str(RUNNER)],env=env,text=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
                until=time.monotonic()+limit+60
                while not pids.exists() and child.poll() is None and time.monotonic()<until: time.sleep(.05)
                if pids.exists():
                    time.sleep(limit)
                    try: self.assert_gone(int(pids.read_text()))
                    except AssertionError: child.kill(); child.communicate(); raise
                    time.sleep(17)  # longer than the runner waits before it says why
                output,said=child.communicate()
            if output.count('x'*70)==3000:
                self.assertEqual(child.returncode,1)
                self.assertIn(f'no output for {limit} s',said)
                return
        self.fail(said)  # `swift` was too slow in each try

    # spectra-scenario: unit-tests / What is read / the last bytes of a run that is ended
    def test_the_last_bytes_of_a_run_that_is_ended_are_kept(self):
        for last,written in ((b'50%\r',b'50%\n'),(b'HALF\xe4\xb8',b'HALF\xe4\xb8')):
            with self.subTest(last=last):
                for limit in (1,10,60):  # a busy machine can need longer than a second for the first bytes
                    if self.ended_after(last,written,limit): break
                else: self.fail('nothing was read within 60 s')

    def ended_after(self, last, written, limit):
        """Whether the bytes were read before the run was ended; if they were, all of them are where they belong."""
        runner=self.runner(); read,write=os.pipe(); lines=[]
        child=subprocess.Popen(['/bin/sleep','300'],stdout=subprocess.PIPE)
        passer=runner.Passer(write); passer.start()
        try:
            child.stdout.close(); source,sink=os.pipe(); child.stdout=os.fdopen(source,'rb')
            os.write(sink,b'one\n'+last)
            why,rest=runner.follow(child,limit,lambda text:(lines.append(text),passer.lines.put(text)))
            read_in_time=bool(lines and rest)
            with unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said:
                self.assertEqual(runner.end_run(child,why,lines,rest,passer),1)
            if read_in_time:
                self.assertEqual(os.read(read,100),b'one\n'+written)
                self.assertIn(last.rstrip(b'\r').decode('utf-8','surrogateescape'),said.getvalue())
                self.assertEqual(self.output_kept(said.getvalue()).read_bytes(),b'one\n'+written)
            return read_in_time
        finally:
            child.kill(); child.wait(); os.close(sink)
            for thread in threading.enumerate():
                if isinstance(thread,runner.Output): thread.join(10)
            child.stdout.close(); os.close(read); os.close(write)

    # spectra-scenario: unit-tests / What is read / the verdict comes last
    def test_the_verdict_is_the_last_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake=Path(tmp)/'swift'
            text=self.TIMED_OUT+"Test Case '-[S.A testOne]' passed (0.010 seconds).\n"+COMPLETE
            fake.write_text(f'#!/usr/bin/env python3\nprint({text!r})\n'); fake.chmod(0o755)
            result=subprocess.run(['python3',str(RUNNER)],env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH']),text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
        self.assertEqual(result.returncode,0)
        self.assertLess(result.stdout.index('Executed 12 tests'),result.stdout.index('slowest tests'))
        self.assertEqual(result.stdout.splitlines()[-1],'Verified XCTest completion: 12 tests.')

    def test_a_full_pipe_that_does_not_block_is_waited_for(self):
        read,write=os.pipe(); os.set_blocking(write,False)
        passer=self.runner().Passer(write); passer.start()
        for text in ('x'*300_000,None): passer.lines.put(text)
        time.sleep(.5); got=0
        while got<300_000 and select.select([read],[],[],30)[0]: got+=len(os.read(read,65536))
        passer.join(30); os.close(read); os.close(write)
        self.assertEqual((got,passer.failure),(300_000,None))

    # The words before the verdict met the full pipe first, and what they left behind stopped the verdict (#474).
    def test_the_verdict_waits_for_a_full_error_pipe_as_well(self):
        runner=self.runner()
        for read_it in (True,False):
            read,write=os.pipe(); os.set_blocking(write,False)
            with self.assertRaises(BlockingIOError):
                while True: os.write(write,b'x'*65536)
            with self.assertRaises(BlockingIOError):
                while True: os.write(write,b'x')
            stream=os.fdopen(write,'w')
            def words():
                runner.report_slowest(["Test Case '-[S.A testOne]' passed (0.010 seconds).\n"])
                runner.say('FAIL: the verdict')
            with unittest.mock.patch.object(runner.sys,'stderr',stream):
                if read_it:
                    speaker=threading.Thread(target=words,daemon=True); speaker.start(); got=b''
                    while b'FAIL: the verdict\n' not in got and select.select([read],[],[],30)[0]: got+=os.read(read,65536)
                    speaker.join(30)
                    self.assertTrue(got.endswith(b"-[S.A testOne] (passed)\nFAIL: the verdict\n"),got[-200:])
                else:  # who pressed Ctrl-C does not wait for a reader
                    started=time.monotonic(); runner.say('FAIL: the verdict',.2)
                    self.assertLess(time.monotonic()-started,20)
            os.close(read); stream.close()

    def test_a_last_line_without_an_end_is_passed_on(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake=Path(tmp)/'swift'
            fake.write_text(f'#!/usr/bin/env python3\nprint({COMPLETE!r}+"TAIL",end="")\n'); fake.chmod(0o755)
            result=subprocess.run(['python3',str(RUNNER)],env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH']),text=True,capture_output=True)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertIn('TAIL',result.stdout)

    # spectra-scenario: unit-tests / What is read / the reader has gone
    def test_a_run_whose_output_cannot_be_passed_on_fails(self):
        # The reader goes before the first line, or when only the verdict of the runner is left to write; stderr can be
        # gone with it, as after `2>&1 | head`.
        for code,late,both in ((0,False,False),(1,False,False),(2,False,False),(0,True,False),(0,False,True),(2,False,True),(0,True,True)):
            with self.subTest(code=code,late=late,both=both), tempfile.TemporaryDirectory() as tmp:
                fake,go=Path(tmp)/'swift',Path(tmp)/'go'
                fake.write_text(f'#!/usr/bin/env python3\nimport os,sys,time\nprint({COMPLETE!r},flush=True)\nuntil=time.monotonic()+60\nwhile not os.path.exists({str(go)!r}) and time.monotonic()<until: time.sleep(.05)\nsys.exit({code})\n')
                fake.chmod(0o755)
                child=subprocess.Popen(['python3',str(RUNNER)],env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH']),stdout=subprocess.PIPE,stderr=subprocess.STDOUT if both else subprocess.PIPE)
                if late:
                    while b'Executed' not in child.stdout.readline(): pass
                    child.stdout.readline()  # the empty line of `print`
                child.stdout.close(); go.touch()
                said='' if both else child.stderr.read().decode()
                if not both: child.stderr.close()
                self.assertEqual(child.wait(60),1,said)
                if not both:
                    self.assertIn('passed on',said)
                    self.assertNotIn('BrokenPipeError',said)

    # spectra-scenario: unit-tests / What is read / the reader has gone and the run goes on
    def test_a_run_is_ended_when_its_reader_has_gone(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake,pids=Path(tmp)/'swift',Path(tmp)/'pids'
            fake.write_text(f'#!/usr/bin/env python3\nimport os,time\nopen({str(pids)!r},"w").write(str(os.getpid()))\nprint("one line\\nHALF",end="",flush=True)\ntime.sleep(180)\n')
            fake.chmod(0o755)
            child=subprocess.Popen(['python3',str(RUNNER)],env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH']),stdout=subprocess.PIPE,stderr=subprocess.PIPE)
            started=time.monotonic(); child.stdout.close(); said=child.stderr.read().decode(); child.stderr.close()
            self.assertLess(time.monotonic()-started,60,'the run was not ended at once, or the machine was too slow for this test')
            self.assertEqual(child.wait(60),1); self.assert_gone(int(pids.read_text()))
        self.assertIn('passed on',said)
        self.assertNotIn('no output for',said)
        self.assertEqual(self.output_kept(said).read_text(),'one line\nHALF')

    # spectra-scenario: unit-tests / What is read / the reader has gone and the run hangs
    def test_a_hung_run_also_says_that_its_output_was_lost(self):
        runner=self.runner(); read,write=os.pipe(); os.close(read)
        child=subprocess.Popen(['/bin/sleep','300'],stdout=subprocess.PIPE)
        passer=runner.Passer(write); passer.start()
        try:
            with unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said:
                self.assertEqual(runner.end_run(child,'no output for 1 s',['one\n'],'rest',passer),1)
        finally: child.kill(); child.wait(); child.stdout.close(); os.close(write)
        self.assertIn('no output for 1 s',said.getvalue()); self.assertIn('could not be passed on',said.getvalue())

    # spectra-scenario: unit-tests / What is read / the reader has gone and swift closed its output
    def test_a_swift_that_closed_its_output_is_ended_when_its_reader_has_gone(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake,pids=Path(tmp)/'swift',Path(tmp)/'pids'
            fake.write_text(f'#!/usr/bin/env python3\nimport os,time\nopen({str(pids)!r},"w").write(str(os.getpid()))\nprint("one line",flush=True)\nos.close(1); os.close(2); time.sleep(180)\n')
            fake.chmod(0o755)
            child=subprocess.Popen(['python3',str(RUNNER)],env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH']),stdout=subprocess.PIPE,stderr=subprocess.PIPE)
            started=time.monotonic(); child.stdout.close(); said=child.stderr.read().decode(); child.stderr.close()
            self.assertLess(time.monotonic()-started,60,'the run was not ended at once, or the machine was too slow for this test')
            self.assertEqual(child.wait(60),1); self.assert_gone(int(pids.read_text()))
        self.assertIn('could not be passed on',said); self.assertNotIn('did not end for',said)
        self.assertEqual(self.output_kept(said).read_text(),'one line\n')

    def test_a_write_that_fails_after_the_output_has_ended_is_seen(self):
        # The same, and the write fails only when the output of `swift` has ended.
        runner=self.runner(); child=subprocess.Popen(['/bin/sleep','300'],stdout=subprocess.PIPE)
        child.stdout.close(); source,sink=os.pipe(); child.stdout=os.fdopen(source,'rb'); os.close(sink)
        looks=[]
        def look():
            looks.append(1)
            if len(looks)>3: raise BrokenPipeError(32,'Broken pipe')
        try:
            started=time.monotonic(); why,rest=runner.follow(child,1000,lambda _:None,look)
            self.assertLess(time.monotonic()-started,300)
            self.assertIn('cannot be passed on ([Errno 32] Broken pipe)',why); self.assertEqual(rest,'')
        finally: child.kill(); child.wait(); child.stdout.close()

    # spectra-scenario: unit-tests / What is read / the reader has gone after more was read
    def test_what_was_read_before_the_reader_went_is_kept(self):
        runner=self.runner(); runner.SOON=.1; put=threading.Event(); kept=self.temporary()
        child=subprocess.Popen(['/bin/sleep','300'],stdout=subprocess.PIPE)
        class Output(runner.Output):
            """Three pieces are there before the first one is taken."""
            def run(self):
                for piece in (b'one\n',b'two\n',b'HALF'): self.pieces.put(piece)
                put.set()
        passer=runner.Passer(os.open(os.devnull,os.O_WRONLY)); passer.start()
        def look():
            self.assertTrue(put.wait(60)); passer.failure=BrokenPipeError(32,'Broken pipe'); raise passer.failure
        passer.look=look
        try:
            with unittest.mock.patch.object(runner,'Output',Output), unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said, \
                 unittest.mock.patch.object(runner.tempfile,'tempdir',kept):
                self.assertEqual(runner.run(child,1000,passer),1)
        finally: child.kill(); child.wait(); child.stdout.close(); os.close(passer.descriptor)
        self.assertIn('cannot be passed on',said.getvalue()); self.assertEqual(self.output_kept(said.getvalue()).read_text(),'one\ntwo\nHALF')

    # spectra-scenario: unit-tests / What is read / nobody reads what it was doing
    def test_a_run_without_a_reader_is_not_looked_at(self):
        runner=self.runner(); child=subprocess.Popen(['/bin/sleep','300'],stdout=subprocess.PIPE)
        passer=runner.Passer(os.open(os.devnull,os.O_WRONLY)); passer.start(); passer.failure=BrokenPipeError(32,'Broken pipe')
        try:
            with unittest.mock.patch.object(runner.sys,'stderr',io.StringIO()) as said, unittest.mock.patch.object(runner,'Look') as looked:
                self.assertEqual(runner.end_run(child,'nobody reads',['one\n'],'',passer),1)
            self.assertEqual(child.wait(timeout=60),-signal.SIGKILL)
        finally: child.kill(); child.wait(); child.stdout.close(); os.close(passer.descriptor)
        looked.assert_not_called(); self.assertNotIn('Its processes',said.getvalue())

    # spectra-scenario: unit-tests / A long run that keeps writing / lines, and dots without a line end
    def test_a_run_that_keeps_talking_is_not_ended(self):
        for piece in ('line\n','.'):
            with self.subTest(piece=piece): self.keep_talking(piece)

    def keep_talking(self, piece):
        # One pause longer than the limit is possible on a busy machine and would rightly end the run.
        for limit in (3, 20, 60):
            with tempfile.TemporaryDirectory() as tmp:
                fake=Path(tmp)/'swift'
                fake.write_text(f'#!/usr/bin/env python3\nimport time\nfor _ in range(4):\n    print({piece!r},end="",flush=True); time.sleep({limit/2})\nprint("\\n"+{COMPLETE!r})\n')
                fake.chmod(0o755)
                env=dict(os.environ,PATH=tmp+os.pathsep+os.environ['PATH'],UNIT_TEST_SILENCE_LIMIT=str(limit),TMPDIR=tmp)
                result=subprocess.run(['python3',str(RUNNER)],env=env,text=True,capture_output=True)
            if result.returncode==0: return
        self.fail(result.stderr)

    # spectra-scenario: unit-tests / The limit is set / values
    def test_a_limit_that_is_no_number_is_refused(self):
        for value in ('','x','0','-1','nan','inf','86401','1e10'):
            with self.subTest(value=value):
                result=self.run_fake(COMPLETE,environment={'UNIT_TEST_SILENCE_LIMIT':value})
                self.assertEqual(result.returncode,2)
                self.assertIn('UNIT_TEST_SILENCE_LIMIT',result.stderr)
                self.assertNotIn('Test Suite',result.stdout)
        self.assertEqual(self.run_fake(COMPLETE,environment={'UNIT_TEST_SILENCE_LIMIT':'86400'}).returncode,0)
        for value,seconds in (('86400',86400),('0.5',.5)):
            with unittest.mock.patch.dict(os.environ,UNIT_TEST_SILENCE_LIMIT=value): self.assertEqual(self.runner().silence_limit(),seconds)

    # spectra-scenario: unit-tests / The limit is set / no value
    def test_without_a_setting_the_limit_is_30_minutes(self):
        with unittest.mock.patch.dict(os.environ):
            os.environ.pop('UNIT_TEST_SILENCE_LIMIT',None)
            self.assertEqual(self.runner().silence_limit(),1800)

if __name__=='__main__': unittest.main()
