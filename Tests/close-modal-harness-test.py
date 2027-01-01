"""Offline tests for close-modal-live.py. No browser, subprocess or GUI."""
import contextlib
import io
import json
from pathlib import Path
import runpy
import subprocess
import unittest

exercise = runpy.run_path(str(Path(__file__).with_name('close-modal-live.py')))['exercise']


class CloseHarnessTests(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.absent = True
        self.fixture = dict(window_id=42, tab_in_window=1, is_current=True, url='file:///fixture',
                            title='owned', blocking_dialog=dict(window_id=42, state='present'))
        self.before = [dict(window_id=11, url='other')]
        self.ready = self.before + [self.fixture]
        self.after = self.ready
        self.status = 1
        self.warning = 'do not repeat the close: safari-browser dialog list --window-id 42'

    def run_case(self, case='file', confirmation='42'):
        listings = iter([self.before, self.ready, self.after])

        def cli(*args):
            self.calls.append(args)
            if args == ('documents', '--json'):
                return subprocess.CompletedProcess(args, 0, json.dumps(next(listings)), '')
            if args == ('open', 'file:///fixture', '--new-window'):
                return subprocess.CompletedProcess(args, 0, '--window-id 42 --tab-in-window 1\n', '')
            self.assertEqual(args, ('close', '--window-id', '42'))
            return subprocess.CompletedProcess(args, self.status, '', self.warning)

        with contextlib.redirect_stdout(io.StringIO()):
            exercise(case, 'file:///fixture', 'owned', cli, lambda _: confirmation, lambda wid: self.absent and wid == 42)

    def closes(self):
        return sum(args[0] == 'close' for args in self.calls)

    def test_blocked_cases(self):
        for case in ['file', 'print']:
            self.calls.clear()
            self.run_case(case)
            self.assertEqual(self.closes(), 1)

    def test_clear(self):
        self.fixture['blocking_dialog']['state'] = 'clear'
        self.status = 0
        self.after = self.before
        self.run_case('clear')
        self.assertEqual(self.closes(), 1)
        self.absent = False
        with self.assertRaises(RuntimeError):
            self.run_case('clear')
        self.absent = True
        self.after = self.ready
        with self.assertRaises(RuntimeError):
            self.run_case('clear')

    def test_false_success_and_unrelated_failures_do_not_pass(self):
        for status, warning in [(0, self.warning), (-9, self.warning), (1, ''), (1, self.warning + '0')]:
            self.calls.clear()
            self.status, self.warning = status, warning
            with self.assertRaises(RuntimeError):
                self.run_case()
            self.assertEqual(self.closes(), 1)

    def test_refuse_ambiguous_target_or_panel(self):
        for change in [dict(url='other'), dict(title='other'), dict(is_current=False), dict(window_id=11),
                       dict(blocking_dialog=dict(state='unknown', window_id=42)),
                       dict(blocking_dialog=dict(state='present', window_id=11))]:
            self.ready = self.before + [dict(self.fixture, **change)]
            with self.assertRaises(RuntimeError):
                self.run_case()
        self.ready = self.before + [self.fixture, dict(window_id=42, url='extra')]
        with self.assertRaises(RuntimeError):
            self.run_case()
        self.assertEqual(self.closes(), 0)

    def test_manual_abort_and_existing_window(self):
        with self.assertRaises(RuntimeError):
            self.run_case(confirmation='')
        self.before = [dict(window_id=42, url='other')]
        with self.assertRaises(RuntimeError):
            self.run_case()
        self.assertEqual(self.closes(), 0)

    def test_disappearing_window_is_not_a_blocked_result(self):
        self.after = self.before
        with self.assertRaises(RuntimeError):
            self.run_case()
        self.assertEqual(self.closes(), 1)


if __name__ == '__main__':
    unittest.main()
