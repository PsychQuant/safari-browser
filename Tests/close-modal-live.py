#!/usr/bin/env python3
"""Manual #595 acceptance. Run once per case in a dedicated, quiet Safari session.

  python3 Tests/close-modal-live.py --live-gui --case clear
  python3 Tests/close-modal-live.py --live-gui --case file
  python3 Tests/close-modal-live.py --live-gui --case print

Use a test profile without a preferred profile override. The operator opens any
panel and leaves it alone until the result. The script never responds to a
dialog, retries close, or cleans up windows. A pending close can take effect
after the operator cancels the panel. No page data or dialog text is logged.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import uuid


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def owned(rows, wid, url, marker, state):
    matches = [row for row in rows if row.get('window_id') == wid]
    require(len(matches) == 1 and sum(row.get('url') == url for row in rows) == 1,
            'Fixture is missing, duplicated or no longer alone in its window.')
    row = matches[0]
    require(row.get('tab_in_window') == 1 and row.get('is_current') is True
            and row.get('url') == url and row.get('title') == marker, 'Fixture identity changed.')
    dialog = row.get('blocking_dialog')
    require(isinstance(dialog, dict) and dialog.get('window_id') == wid and dialog.get('state') == state,
            'Expected dialog state was not observed in the fixture window.')


def exercise(case, url, marker, cli, confirm, window_absent):
    def documents():
        listing = cli('documents', '--json')
        require(listing.returncode == 0, 'documents failed.')
        rows = json.loads(listing.stdout)
        require(isinstance(rows, list) and all(isinstance(r, dict) and type(r.get('window_id')) is int
                                               and r['window_id'] > 0 for r in rows), 'Incomplete window identity.')
        return rows

    before = documents()
    opened = cli('open', url, '--new-window')
    match = re.fullmatch(r'--window-id ([1-9][0-9]*) --tab-in-window 1', opened.stdout.strip())
    require(opened.returncode == 0 and match, 'No dedicated window receipt. Check open settings.')
    wid = int(match[1])
    require(all(row['window_id'] != wid for row in before), 'Window id already in use.')
    instruction = 'Keep the panel closed.' if case == 'clear' else 'Click the control and leave the panel open.'
    print(f'Fixture {marker} in window {wid}. {instruction}')
    require(confirm(f'Type {wid} to send ONE close to this test window: ') == str(wid), 'Aborted.')
    state = 'clear' if case == 'clear' else 'present'
    owned(documents(), wid, url, marker, state)
    result = cli('close', '--window-id', str(wid))
    after = documents()
    require({r['window_id'] for r in before} <= {r['window_id'] for r in after},
            'An unrelated window disappeared during the test.')
    if case == 'clear':
        require(result.returncode == 0, 'Ordinary close failed.')
        require(all(r['window_id'] != wid and r.get('url') != url for r in after), 'Fixture tab survived.')
        # documents lists tabs only. Do not confuse a zero-tab window with a closed window.
        require(window_absent(wid), 'Could not establish that the dedicated window is gone.')
    else:
        owned(after, wid, url, marker, state)
        require(result.returncode > 0, 'A blocked close succeeded or the process was killed.')
        require(re.search(rf'dialog list --window-id {wid}(?:\s|$)', result.stderr) and 'do not repeat the close' in result.stderr,
                'Missing scoped delayed-close warning.')
    print(f'PASS {case} (close exit {result.returncode})')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--live-gui', action='store_true', required=True)
    parser.add_argument('--case', choices=['clear', 'file', 'print'], required=True)
    parser.add_argument('--binary', type=Path, default=Path('.build/debug/safari-browser'))
    args = parser.parse_args()
    if sys.platform != 'darwin' or not sys.stdin.isatty() or not args.binary.is_file():
        parser.error('Requires macOS, an interactive terminal and a built CLI.')
    binary = args.binary.resolve()

    def cli(*flags):
        return subprocess.run([binary, *flags], text=True, capture_output=True, timeout=40)

    def window_absent(wid):
        script = f'tell application "Safari" to return (exists window id {wid})'
        result = subprocess.run(['/usr/bin/osascript', '-e', script], text=True, capture_output=True, timeout=5)
        return result.returncode == 0 and result.stdout.strip() == 'false'

    marker = 'sb-close-' + uuid.uuid4().hex
    control = {'clear': 'No panel', 'print': '<button onclick="window.print()">Print</button>',
               'file': '<input type="file">'}[args.case]
    with tempfile.TemporaryDirectory() as tmp:
        page = Path(tmp).resolve() / (marker + '.html')
        page.write_text(f'<!doctype html><title>{marker}</title><h1>{marker}</h1>{control}', encoding='utf-8')
        try:
            exercise(args.case, page.as_uri(), marker, cli, input, window_absent)
        finally:
            print('Inspect the fixture manually. A pending close may still run. Do not repeat it.')


if __name__ == '__main__':
    try:
        main()
    except (OSError, EOFError, KeyboardInterrupt, ValueError, RuntimeError, subprocess.TimeoutExpired) as error:
        sys.exit('FAIL: ' + (str(error) if isinstance(error, RuntimeError) else type(error).__name__))
