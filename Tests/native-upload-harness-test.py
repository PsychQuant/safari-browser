#!/usr/bin/env python3
"""Non-GUI tests for native-upload-live.py; no Safari or pasteboard access."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import argparse

spec = importlib.util.spec_from_file_location('native_upload_live', Path(__file__).with_name('native-upload-live.py'))
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)

class AcceptanceTests(unittest.TestCase):
    expected = {'name': '.隱藏 空白\'檔案.txt', 'size': 12, 'sha256': 'a' * 64}
    def result(self, case='success', **changes):
        values = dict(command={'status': 'ok', 'exitCode': 0, 'confirmationCount': 1, 'timeoutObserved': False, 'diagnosticsComplete': True},
                      page={'count': 1, 'name': self.expected['name'], 'size': 12, 'hash': 'a' * 64, 'trusted': True},
                      expected=self.expected, observed_panel=True, observer='observed', clipboard_equal=True, cleanup='closed')
        values.update(changes)
        return fixture.acceptance(case, **values)
    def testPositiveRequiresReceiptBytesAndCleanup(self):
        self.assertEqual(self.result()['status'], 'pass')
        for changes in ({'cleanup': 'retained'}, {'clipboard_equal': False}, {'page': {'count': 0}},
                        {'command': {'status': 'timeout', 'exitCode': -9}},
                        {'command': {'status': 'error', 'exitCode': 1, 'cleanupFailed': True}},
                        {'page': {'count': 1, 'name': self.expected['name'], 'size': 12, 'hash': 'b' * 64, 'trusted': True}}):
            self.assertEqual(self.result(**changes)['status'], 'fail')
    def testNegativeCannotCountSuccessfulCommandOrReceipt(self):
        self.assertEqual(self.result('cancel', observer='cancelled')['status'], 'fail')
        command = {'status': 'error', 'exitCode': 1, 'confirmationCount': 0, 'timeoutObserved': True, 'diagnosticsComplete': True}
        self.assertEqual(self.result('timeout', command=command)['status'], 'fail')
    def testNegativeMustObservePanelAndNeverAcceptOuterKill(self):
        command = {'status': 'error', 'exitCode': 1, 'confirmationCount': 0, 'timeoutObserved': True, 'diagnosticsComplete': True}
        page = {'count': 0, 'trusted': False, 'hash': None}
        self.assertEqual(self.result('timeout', command=command, page=page, observed_panel=False, observer='not-observed')['status'], 'skip')
        self.assertEqual(self.result('timeout', command={**command, 'status': 'timeout'}, page=page)['status'], 'fail')
        self.assertEqual(self.result('timeout', command=command, page=page)['status'], 'pass')
        self.assertEqual(self.result('cancel', command=command, page=page, observer='cancelled')['status'], 'pass')
        self.assertEqual(self.result('cancel', command=command, page=page, observer='unknown')['status'], 'fail')
    def testNegativeConfirmationCannotPass(self):
        command = {'status': 'error', 'exitCode': 1, 'confirmationCount': 1, 'timeoutObserved': True, 'diagnosticsComplete': True}
        self.assertEqual(self.result('timeout', command=command, page={'count': 0})['status'], 'fail')

class OwnershipTests(unittest.TestCase):
    marker = 'sb-upload-' + 'a' * 32
    url = 'http://127.0.0.1:43123/' + marker
    def testNoOptInNeverConstructsRunner(self):
        with patch.object(fixture, 'Runner') as runner, patch('builtins.print'):
            self.assertEqual(fixture.main([]), 77)
            runner.assert_not_called()
    def testIdentityRejectsInjectionAndNonexactTarget(self):
        for window, url, marker in [(True, self.url, self.marker), (0, self.url, self.marker),
                                    (42, self.url + '/other', self.marker),
                                    (42, self.url, self.marker + '\nclose windows')]:
            with self.assertRaises(ValueError):
                fixture.identity(window, url, marker)
    def testCleanupFailureIsNeverRetried(self):
        class Runner:
            calls = 0
            def native(self, *args):
                self.calls += 1
                raise RuntimeError('uncertain_cancel_or_close')
        runner = Runner()
        h = fixture.Harness(runner, Path('/test'), Path('/test'), Path('/test'), argparse.Namespace())
        h.window_id, h.url, h.marker = 42, self.url, self.marker
        self.assertEqual(h.cleanup(), ('retained', None))
        self.assertEqual(h.cleanup(), ('retained', None))
        self.assertEqual(runner.calls, 1)
    def testConcurrentObserverPreventsCleanupActions(self):
        class Thread:
            def is_alive(self): return True
        with patch.object(fixture, 'Runner') as runner:
            h = fixture.Harness(runner, Path('/test'), Path('/test'), Path('/test'), argparse.Namespace())
            h.window_id, h.url, h.marker = 42, self.url, self.marker
            h.observer_thread = Thread()
            self.assertEqual(h.cleanup(), ('retained', None))
            runner.native.assert_not_called()
    def testTheWindowOpensThroughTheProgramAndInTheGivenProfile(self):
        self.assertEqual(fixture.opening_arguments(self.url, 'Work'),
                         ['open', self.url, '--new-window', '--profile', 'Work', '--allow-hid'])
        self.assertNotIn('--profile', fixture.opening_arguments(self.url, None))
        # It takes the profile of the window in front.
        self.assertNotIn('make new', fixture.creation_script(self.url, self.marker))
    def testThePreflightReadsTheAnswerBelowTheNameOfTheProfile(self):
        for output, clear in ((b'no blocking dialog found\n', True), ('the windows of profile "個人"\nno blocking dialog found\n'.encode(), True),
                              (b'the windows of profile "W"\n[1] a dialog\n', False), (b'', False)):
            self.assertEqual(fixture.no_dialog({'status': 'ok'}, output), clear)
        self.assertFalse(fixture.no_dialog({'status': 'timeout'}, b'no blocking dialog found'))
    def testEveryCommandUsesTheProfileOfTheWindow(self):
        for given, expected in ((['--profile', 'Work'], 'Work'), ([], '')):
            with tempfile.TemporaryDirectory() as directory, patch.object(fixture, 'Runner') as runner, patch('builtins.print'), \
                    patch.object(fixture.sys, 'platform', 'darwin'):
                runner.return_value.env = {}
                looked = []
                def run(argv, limit):
                    looked.append((argv[1:], runner.return_value.env['SAFARI_BROWSER_PROFILE']))
                    return {'status': 'error', 'exitCode': 1}, b''
                runner.return_value.run.side_effect = run
                self.assertEqual(fixture.main(['--live-gui', '--binary', __file__, '--directory', directory, *given]), 77)
                # Only the look for dialogs is for the windows of every profile.
                self.assertEqual(looked, [(['dialog', 'list'], '')])
                self.assertEqual(runner.return_value.env['SAFARI_BROWSER_PROFILE'], expected)
        with patch('sys.stderr'), self.assertRaises(SystemExit):
            fixture.main(['--live-gui', '--binary', __file__, '--profile', ''])
    def testAnInterruptedRunSaysThatTheClipboardWasNotPutBack(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(fixture, 'Runner') as runner, patch('builtins.print'), \
                patch.object(fixture.sys, 'platform', 'darwin'):
            runner.return_value.env = {}
            runner.return_value.run.side_effect = KeyboardInterrupt
            self.assertEqual(fixture.main(['--live-gui', '--binary', __file__, '--directory', directory]), 130)
            report = json.loads(next(Path(directory).glob('*/report.json')).read_text())
            self.assertEqual((report['status'], report['reason']), ('fail', 'interrupted_the_clipboard_and_an_own_window_may_be_left'))
    def testAWindowThatDidNotOpenIsNamedInTheReport(self):
        for opened, native, reason in ((('error', 1), None, 'open_failed_see_its_stderr_is_the_profile_right'),
                                       (('timeout', -9), None, 'opening_did_not_end_a_window_may_be_left_open'),
                                       (('ok', 0), RuntimeError('none'), 'own_window_opened_but_not_found_it_is_left_open')):
            class Runner:
                def run(self, argv, limit):
                    return ({'status': 'ok', 'exitCode': 0}, b'0' * 64) if len(argv) == 1 else ({'status': opened[0], 'exitCode': opened[1]}, b'')
                def native(self, *args): raise native
            with tempfile.TemporaryDirectory() as directory:
                options = argparse.Namespace(profile='Work', size_bytes=20, page_event='change', after_selection='keep', timeout_seconds=3)
                report = fixture.Harness(Runner(), Path('/test'), Path(directory), Path('/print'), options).exercise('success')
                self.assertEqual((report['status'], report['reason']), ('fail', reason))
                self.assertEqual([p for p in Path(directory).rglob('*.txt')], [])
    def testReservedCancellationCannotDispatchAgain(self):
        source = fixture.cleanup_script(42, self.url, self.marker, True)
        self.assertNotIn('perform action "AXPress"', source)
        self.assertIn('Cancel already reserved; no retry', source)
        self.assertEqual(source.count('close window id 42'), 1)
    def testScriptsAreBoundToOwnedPanelAndNeverUseHIDOrPrint(self):
        for source in [fixture.observer_script(42, self.url, self.marker, True),
                       fixture.cleanup_script(42, self.url, self.marker)]:
            self.assertIn('"AXIdentifier" of ownedPanel) is not "open-panel"', source)
            self.assertIn('"AXIdentifier" of cancelButton) is not "CancelButton"', source)
            self.assertIn('if not frontmost', source)
            self.assertEqual(source.count('perform action "AXPress" of cancelButton'), 1)
            for forbidden in ('keystroke', 'key code', 'AXConfirm', 'AXPrint', 'default button'):
                self.assertNotIn(forbidden, source)
    def testRenderedTruncationCannotProveZeroConfirmations(self):
        with tempfile.TemporaryDirectory() as directory:
            runner = fixture.Runner(Path(directory))
            def result(*args, **kwargs):
                runner.local.stderr = 'file dialog trace: omitted…[truncated]\n'.encode()
                return {'status': 'error', 'exitCode': 1, 'stderrTruncated': False}, b''
            with patch.object(runner.bounded, 'run_process', side_effect=result):
                record, _ = runner.run(['/not-executed'], 1)
            self.assertFalse(record['diagnosticsComplete'])
            self.assertEqual(record['confirmationCount'], 0)

    def testFingerprintReadsWithoutPasteboardWrites(self):
        self.assertIn('board.changeCount == generation', fixture.FINGERPRINT_SWIFT)
        self.assertIn('SHA256()', fixture.FINGERPRINT_SWIFT)
        for forbidden in ('clearContents', 'setData', 'writeObjects', 'setString'):
            self.assertNotIn(forbidden, fixture.FINGERPRINT_SWIFT)


if __name__ == '__main__':
    unittest.main()
