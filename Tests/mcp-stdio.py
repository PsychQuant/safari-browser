#!/usr/bin/env python3
"""Real MCP/CLI parity without touching Safari UI or user databases. Refs #110."""
import faulthandler
import json
import os
from pathlib import Path
import queue
import shutil
import uuid
import struct
import sys
import tempfile
import subprocess
import threading
import time
import unittest

BIN = str(Path(os.environ.get('SAFARI_BROWSER_BIN', '.build/debug/safari-browser')).resolve())
WORKER_MODE = os.environ.get('SAFARI_BROWSER_TEST_WORKER_MODE')
MODE_ARGS = ['--worker-mode=' + WORKER_MODE] if WORKER_MODE else []
MODERN = '2026-07-28'
META = {'io.modelcontextprotocol/protocolVersion': MODERN,
        'io.modelcontextprotocol/clientCapabilities': {}}
# How long to wait for what should happen, in seconds. Each wait ends as soon as it happens; the limit is wide because
# a busy machine may need seconds to launch a process (#453).
WAIT = 60
# How long what must be ended runs by itself, in milliseconds: longer than any wait here, and so is the server's own
# time limit (300 s unless given), so that a wait that ends well shows that it was ended.
SLOW = '240000'
# No test may wait for ever, also not in a write or a read that has no limit of its own: after this many seconds in one
# test the script ends with status 1 and shows where it stood.
LONGEST_TEST = 900

class Client:
    def __init__(self, *args, binary=BIN, worker_mode=WORKER_MODE, environment=None):
        self.mode = worker_mode or 'persistent'
        mode_args = ['--worker-mode=' + worker_mode] if worker_mode else []
        self.process = subprocess.Popen([binary, 'mcp', *mode_args, *args], stdin=subprocess.PIPE,
                                        stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=environment)
        self.lines = queue.Queue()
        self.thread = threading.Thread(target=self._read, daemon=True)
        self.thread.start()
        self.identifier = 0
    def _read(self):
        for line in self.process.stdout:
            self.lines.put(line)
        self.lines.put(None)
    def send(self, method, params=None, modern=True, identifier=None, notification=False):
        self.identifier += 1
        request = {'jsonrpc': '2.0', 'method': method}
        if not notification:
            request['id'] = self.identifier if identifier is None else identifier
        p = dict(params or {})
        if modern and not notification:
            p['_meta'] = META
        if p:
            request['params'] = p
        self.process.stdin.write(json.dumps(request).encode() + b'\n')
        self.process.stdin.flush()
        return request.get('id')
    def receive(self, timeout=WAIT):
        line = self.lines.get(timeout=timeout)
        if line is None:
            raise AssertionError('server stdout ended: ' + self.process.stderr.read().decode(errors='replace'))
        return json.loads(line)
    def call(self, name, arguments=None, modern=True):
        identifier = self.send('tools/call', {'name': name, 'arguments': arguments or {}}, modern)
        response = self.receive()
        assert response['id'] == identifier, response
        return response
    def call_when_free(self):
        """A short call, made again while the server says that it is busy with another one."""
        deadline = time.monotonic() + WAIT
        while True:
            result = self.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result']
            if not result['isError'] or time.monotonic() >= deadline:
                return result
            failure = str(result['structuredContent'].get('failure'))
            assert 'Another tool is running or stopping' in failure or 'cleanup is pending' in failure, result
            time.sleep(0.05)
    def close(self):
        if self.process.stderr.closed:
            return b''
        if not self.process.stdin.closed:
            self.process.stdin.close()
        try:
            self.process.wait(timeout=WAIT)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
            raise AssertionError('MCP process did not clean up after EOF')
        self.thread.join(timeout=WAIT)
        stderr = self.process.stderr.read()
        self.process.stdout.close()
        self.process.stderr.close()
        return stderr

class MCPStdioTests(unittest.TestCase):
    def setUp(self):
        faulthandler.dump_traceback_later(LONGEST_TEST, exit=True)
        self.addCleanup(faulthandler.cancel_dump_traceback_later)
        self.client = Client()
        self.addCleanup(self.client.close)
    def test_modern_full_catalog_and_every_public_help_route(self):
        tools, cursor = [], None
        while True:
            self.client.send('tools/list', {'cursor': cursor} if cursor else {})
            result = self.client.receive()['result']
            self.assertEqual(result['resultType'], 'complete')
            tools.extend(result['tools'])
            cursor = result.get('nextCursor')
            if cursor is None:
                break
        # A new command is added to the list on purpose (#306); a failure names what differs,
        # and the help of every tool is still checked after it.
        self.maxDiff = None
        names = [t['name'] for t in tools]
        self.assertEqual(len(names), len(set(names)), 'a tool is listed twice')
        with self.subTest('names'):
            expected = (Path(__file__).parent / 'Fixtures/mcp-tool-names.txt').read_text().split()
            self.assertEqual(sorted(names), expected)
        for tool in tools:
            with self.subTest(tool=tool['name']):
                args = {'options': {'help': True}} if 'help' in tool['inputSchema']['properties']['options']['properties'] else {}
                schema = tool['inputSchema']
                for group in ('positionals', 'options'):
                    block = schema['properties'][group]
                    for key in block.get('required', []):
                        item = block['properties'][key]
                        value = True if item['type'] == 'boolean' else ['0'] if item['type'] == 'array' else '0'
                        args.setdefault(group, {})[key] = value
                response = self.client.call(tool['name'], args)
                result = response['result']
                self.assertFalse(result['isError'], result)
                self.assertEqual(result['structuredContent']['exit_code'], 0)
                self.assertTrue(result['structuredContent']['capture_complete'])
                path = '' if tool['name'] == 'safari.help' else ' ' + tool['name'].removeprefix('safari.').replace('.', ' ')
                self.assertIn('USAGE: safari-browser' + path, result['structuredContent']['stdout']['data'])
    def test_actual_async_wait_and_invalid_sync_value_match_cli(self):
        cases = [(['wait', '0'], 'safari.wait', {'positionals': {'milliseconds': '0'}}),
                 (['history', '--limit=invalid'], 'safari.history', {'options': {'limit': 'invalid'}}),
                 (['wait', '--url=a', '--document=2', '--', '0'], 'safari.wait', {'options': {'url': 'a', 'document': '2'}, 'positionals': {'milliseconds': '0'}})]
        for argv, name, args in cases:
            with self.subTest(argv=argv):
                cli = subprocess.run([BIN] + argv, capture_output=True, timeout=WAIT)
                result = self.client.call(name, args)['result']
                captured = result['structuredContent']
                self.assertEqual(captured['exit_code'], cli.returncode)
                self.assertEqual(captured['stdout']['data'].encode(), cli.stdout)
                self.assertEqual(captured['stderr']['data'].encode(), cli.stderr)
                self.assertEqual(result['isError'], cli.returncode != 0)
    def test_exec_stdin_is_separate_and_following_rpc_still_works(self):
        # A malformed script fails before Safari dispatch, proving exec consumed
        # supplied stdin rather than waiting on the MCP request stream.
        result = self.client.call('safari.exec', {'stdin': 'not a valid script'})['result']
        self.assertTrue(result['isError'])
        self.assertNotEqual(result['structuredContent']['exit_code'], 0)
        result = self.client.call('safari.exec', {'stdin': '[{"cmd":"wait","args":["0"]}]'})['result']
        self.assertFalse(result['isError'], result)
        self.assertEqual(json.loads(result['structuredContent']['stdout']['data'])[0]['status'], 'ok')
        self.client.send('ping')
        self.assertEqual(self.client.receive()['result']['resultType'], 'complete')
    def test_cancel_busy_ping_and_eof(self):
        self.client.send('tools/call', {'name': 'safari.wait', 'arguments': {'positionals': {'milliseconds': SLOW}}}, identifier='slow')
        self.client.send('ping', identifier='ping')
        self.assertEqual(self.client.receive()['id'], 'ping')
        busy = self.client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result']
        self.assertTrue(busy['isError'])
        self.assertIn('not executed', busy['structuredContent']['failure'])
        self.client.send('notifications/cancelled', {'requestId': 'slow'}, notification=True)
        free = self.client.call_when_free()
        self.assertFalse(free['isError'], free)
        self.client.send('ping', identifier='after')
        self.assertEqual(self.client.receive()['id'], 'after')
        self.client.send('tools/call', {'name': 'safari.wait', 'arguments': {'positionals': {'milliseconds': SLOW}}}, identifier='eof')
        self.assertEqual(self.client.close(), b'')  # it gives up after WAIT, long before the call would end
    # spectra-scenario: mcp-cli-facade / The version of the server / the server that is started
    def test_the_server_that_is_started_names_the_version_of_its_program(self):
        version = subprocess.run([BIN, '--version'], capture_output=True, text=True, check=True, timeout=WAIT).stdout.strip()
        self.assertTrue(version)
        expected = {'name': 'safari-browser', 'version': version}
        self.client.send('server/discover')
        self.assertEqual(self.client.receive()['result']['_meta']['io.modelcontextprotocol/serverInfo'], expected)
        self.client.send('initialize', {'protocolVersion': '2025-11-25', 'capabilities': {}, 'clientInfo': {'name': 'test', 'version': '1'}}, modern=False)
        self.assertEqual(self.client.receive()['result']['serverInfo'], expected)
    def test_legacy_and_malformed_messages(self):
        self.client.send('initialize', {'protocolVersion': '2025-11-25', 'capabilities': {}, 'clientInfo': {'name': 'test', 'version': '1'}}, modern=False)
        self.assertEqual(self.client.receive()['result']['protocolVersion'], '2025-11-25')
        self.client.send('notifications/initialized', notification=True)
        result = self.client.call('safari.wait', {'positionals': {'milliseconds': '0'}}, modern=False)['result']
        self.assertNotIn('resultType', result)
        self.client.process.stdin.write(b'{bad}\n')
        self.client.process.stdin.flush()
        self.assertEqual(self.client.receive()['error']['code'], -32700)
        self.client.send('ping', identifier=True)
        self.assertEqual(self.client.receive()['error']['code'], -32600)
        self.client.send('server/discover')
        self.assertIn(MODERN, self.client.receive()['result']['supportedVersions'])
    def test_atomic_executable_replacement_refuses_new_image(self):
        # Modify only LC_UUID in a private copy, then re-sign before replacement.
        # The loaded server still sees the old UUID; its next worker sees the new one.
        with tempfile.TemporaryDirectory(prefix='safari-mcp-image-') as directory:
            executable = Path(directory) / 'safari-browser'
            replacement = Path(directory) / 'replacement'
            shutil.copy2(BIN, executable)
            client = Client(binary=str(executable))
            try:
                warm = client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result']
                self.assertFalse(warm['isError'], warm)
                data = bytearray(executable.read_bytes())
                self.assertEqual(struct.unpack_from('<I', data)[0], 0xfeedfacf)
                count = struct.unpack_from('<I', data, 16)[0]
                offset, found = 32, False
                for _ in range(count):
                    command, size = struct.unpack_from('<II', data, offset)
                    if command == 0x1b:
                        data[offset + 8] ^= 1
                        found = True
                        break
                    offset += size
                self.assertTrue(found)
                replacement.write_bytes(data)
                replacement.chmod(0o755)
                signed = subprocess.run(['/usr/bin/codesign', '--force', '--sign', '-', str(replacement)], capture_output=True, timeout=WAIT)
                self.assertEqual(signed.returncode, 0, signed.stderr)
                os.replace(replacement, executable)
                result = client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result']
                self.assertTrue(result['isError'])
                self.assertIn('executable changed', result['structuredContent']['stderr']['data'])
                self.assertIn('not executed', result['structuredContent']['stderr']['data'])
                client.send('ping')
                self.assertIn('result', client.receive())
            finally:
                client.close()

    def test_launcher_ignoring_sigchld_still_allows_repeated_calls(self):
        with tempfile.TemporaryDirectory(prefix='mcp-sigchld-', dir='/tmp') as directory:
            launcher = Path(directory, 'launcher')
            launcher.write_text('#!' + sys.executable + '\nimport os,signal,sys\nsignal.signal(signal.SIGCHLD,signal.SIG_IGN)\nos.execv(' + repr(BIN) + ', [' + repr(BIN) + '] + sys.argv[1:])\n')
            launcher.chmod(0o700)
            client = Client(binary=str(launcher))
            try:
                for _ in range(2):
                    result = client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result']
                    self.assertFalse(result['isError'], result)
                    self.assertEqual(result['structuredContent']['exit_code'], 0)
            finally:
                client.close()

    def test_backpressured_output_does_not_block_eof_or_cancellation(self):
        for cancel in (False, True):
            with self.subTest(cancel=cancel):
                process = subprocess.Popen([BIN, 'mcp', *MODE_ARGS], stdin=subprocess.PIPE,
                                           stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                def send(identifier, method, params, notification=False):
                    request = {'jsonrpc': '2.0', 'method': method, 'params': dict(params)}
                    if not notification:
                        request['id'] = identifier
                        request['params']['_meta'] = META
                    process.stdin.write(json.dumps(request).encode() + b'\n')
                    process.stdin.flush()
                try:
                    send('slow', 'tools/call', {'name': 'safari.wait', 'arguments': {'positionals': {'milliseconds': SLOW}}})
                    # Wait until the real worker exists, so cancellation cannot
                    # accidentally pass by cancelling a call before it starts.
                    deadline = time.monotonic() + WAIT
                    child = None
                    actual = None
                    info = None
                    while time.monotonic() < deadline:
                        child = subprocess.run(['/usr/bin/pgrep', '-P', str(process.pid)], capture_output=True)
                        if child.returncode == 0:
                            leader = int(child.stdout.split()[0])
                            actual = subprocess.run(['/usr/bin/pgrep', '-P', str(leader)], capture_output=True)
                            if actual.returncode == 0:
                                worker = int(actual.stdout.split()[0])
                                info = self.process_info(worker)
                                entry = '__mcp-worker' if (WORKER_MODE or 'persistent') == 'persistent' else '__mcp-exec'
                                if info and info[1] == leader and info[2] == leader and entry in info[4]:
                                    break

                        time.sleep(0.01)
                    self.assertIsNotNone(child, 'group leader did not start')
                    self.assertEqual(child.returncode, 0, 'group leader did not start')
                    self.assertIsNotNone(actual, 'actual worker did not start')
                    self.assertEqual(actual.returncode, 0, 'actual worker did not start')
                    self.assertIsNotNone(info, 'actual worker identity was not observed')
                    self.assertEqual(info[1], leader)
                    self.assertEqual(info[2], leader)
                    self.assertIn(entry, info[4])
                    send('x' * 262144, 'ping', {})
                    if cancel:
                        send(None, 'notifications/cancelled', {'requestId': 'slow'}, notification=True)
                        deadline = time.monotonic() + WAIT
                        while time.monotonic() < deadline:
                            child = subprocess.run(['/usr/bin/pgrep', '-P', str(process.pid)], capture_output=True)
                            if child.returncode == 1:
                                break
                            time.sleep(0.01)
                        self.assertEqual(child.returncode, 1, 'cancel blocked behind stdout')
                    process.stdin.close()
                    process.wait(timeout=WAIT)
                finally:
                    if process.poll() is None:
                        process.kill()
                        process.wait()
                    if not process.stdin.closed:
                        process.stdin.close()
                    process.stdout.close()
                    process.stderr.close()

    @staticmethod
    def process_info(pid):
        result = subprocess.run(['/bin/ps', '-o', 'pid=,ppid=,pgid=,stat=,command=', '-p', str(pid)], capture_output=True, text=True)
        fields = result.stdout.strip().split(None, 4)
        if result.returncode or len(fields) != 5:
            return None
        return (int(fields[0]), int(fields[1]), int(fields[2]), fields[3], fields[4])

    def test_private_oneshot_bootstrap_requires_owned_descriptors(self):
        result = subprocess.run([BIN, 'wait', '0'], env=dict(os.environ, SAFARI_BROWSER_MCP_DIRECT='2'),
                                capture_output=True, start_new_session=True, timeout=WAIT)
        self.assertEqual(result.returncode, 64)
        self.assertEqual(result.stdout, b'')
        self.assertIn(b'Invalid isolated worker bootstrap', result.stderr)

    def test_host_death_retires_actual_workers_including_large_argument_preselection(self):
        # No observed PID is used as signal authority. A failing old worker runs
        # only a wait of `alone` seconds and exits naturally; only our Popen host is killed.
        alone = 2 * WAIT
        def table():
            rows = {}
            output = subprocess.check_output(['/bin/ps', '-axo', 'pid=,ppid=,stat=,comm='], text=True)
            for line in output.splitlines():
                fields = line.split(None, 3)
                if len(fields) == 4:
                    rows[int(fields[0])] = (int(fields[1]), fields[2], fields[3])
            return rows

        for large in (False, True):
            with self.subTest(mode=self.client.mode, large=large):
                client = Client()
                observed = set()
                try:
                    warm = client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result']
                    self.assertFalse(warm['isError'], warm)
                    value = ('0' * (os.sysconf('SC_ARG_MAX') // 2 + 4096) if large else '') + str(alone * 1000)
                    client.send('tools/call', {'name': 'safari.wait', 'arguments': {'positionals': {'milliseconds': value}}})
                    busy = client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result']
                    self.assertTrue(busy['isError'])
                    self.assertIn('Another tool is running or stopping', busy['structuredContent']['failure'])
                    deadline = time.monotonic() + WAIT
                    while time.monotonic() < deadline:
                        rows = table()
                        owned = {client.process.pid}
                        for _ in range(4):
                            owned.update(pid for pid, row in rows.items() if row[0] in owned)
                        observed = owned - {client.process.pid}
                        if observed:
                            # Give the fresh helper a scheduling opportunity to
                            # spawn its worker; capture the entire owned tree.
                            time.sleep(.1)
                            rows = table()
                            for _ in range(4):
                                owned.update(pid for pid, row in rows.items() if row[0] in owned)
                            observed = owned - {client.process.pid}
                            break
                        time.sleep(.01)
                    self.assertTrue(observed, 'No actual execution process was observed')
                    client.process.kill()
                    client.process.wait(timeout=WAIT)
                    deadline = time.monotonic() + WAIT
                    live = observed
                    while live and time.monotonic() < deadline:
                        rows = table()
                        live = {pid for pid in observed if pid in rows and not rows[pid][1].startswith('Z')}
                        if live:
                            time.sleep(.02)
                    self.assertFalse(live, 'Actual owned worker survived MCP host death')
                finally:
                    client.close()
                    # A RED old runner may be orphaned; do not signal from ps.
                    # The harmless fixture is time-bounded, and we observe its
                    # natural completion before allowing the test to finish.
                    deadline = time.monotonic() + alone + WAIT
                    while observed and time.monotonic() < deadline:
                        rows = table()
                        observed = {pid for pid in observed if pid in rows and not rows[pid][1].startswith('Z')}
                        if observed:
                            time.sleep(.05)
                    self.assertFalse(observed, 'Bounded fixture did not finish naturally')

    def test_nested_exec_children_stay_owned_through_cancel_and_eof(self):
        for cancel in (False, True):
            with self.subTest(cancel=cancel):
                client = Client()
                grandchild = None
                try:
                    client.send('tools/call', {'name': 'safari.exec', 'arguments': {'stdin': '[{"cmd":"wait","args":["' + SLOW + '"]}]'}}, identifier='nested')
                    deadline = time.monotonic() + WAIT
                    while time.monotonic() < deadline:
                        child = subprocess.run(['/usr/bin/pgrep', '-P', str(client.process.pid)], capture_output=True, text=True)
                        if child.stdout.strip():
                            leader = int(child.stdout.split()[0])
                            leader_info = self.process_info(leader)
                            if not leader_info:
                                continue
                            children = subprocess.run(['/usr/bin/pgrep', '-P', str(leader)], capture_output=True, text=True)
                            if not children.stdout.strip():
                                continue
                            worker = int(children.stdout.split()[0])
                            worker_info = self.process_info(worker)
                            entry = '__mcp-worker' if client.mode == 'persistent' else '__mcp-exec'
                            if not worker_info or entry not in worker_info[4]:
                                continue
                            nested = subprocess.run(['/usr/bin/pgrep', '-P', str(worker)], capture_output=True, text=True)
                            if nested.stdout.strip():
                                grandchild = int(nested.stdout.split()[0])
                                info = self.process_info(grandchild)
                                if info and 'wait ' + SLOW in info[4]:
                                    self.assertEqual(leader_info[2], leader)
                                    self.assertEqual(worker_info[1], leader)
                                    self.assertEqual(worker_info[2], leader)
                                    self.assertEqual(info[1], worker)
                                    break
                        time.sleep(0.01)
                    self.assertIsNotNone(grandchild, 'nested CLI did not start')
                    self.assertIsNotNone(info, 'nested CLI was not observable')
                    self.assertIn('wait ' + SLOW, info[4])
                    self.assertEqual(info[2], leader, 'nested CLI escaped the locally launched worker/supervisor group')
                    time.sleep(0.05)
                    if cancel:
                        client.send('notifications/cancelled', {'requestId': 'nested'}, notification=True)
                    else:
                        client.close()
                    deadline = time.monotonic() + WAIT
                    while time.monotonic() < deadline:
                        info = self.process_info(grandchild)
                        if info is None or info[3].startswith('Z'):
                            break
                        time.sleep(0.01)
                    self.assertTrue(info is None or info[3].startswith('Z'), 'nested CLI survived cancellation/EOF')
                finally:
                    client.close()
                    # Cleanup is performed by the host's locally owned process
                    # reservation. A stale ps result is never authority to signal.

    def test_explicit_daemon_can_detach_and_is_stopped_after_test(self):
        directory = tempfile.mkdtemp(prefix='mcp-', dir='/tmp')
        name = 'mcp-' + uuid.uuid4().hex[:8]
        options = {'name': name, 'socket-dir': directory}
        try:
            result = self.client.call('safari.daemon.start', {'options': options})['result']
            self.assertFalse(result['isError'], result)
            message = result['structuredContent']['stdout']['data']
            daemon_pid = int(message.split('(pid ')[1].split(')')[0])
            info = self.process_info(daemon_pid)
            self.assertIsNotNone(info)
            self.assertEqual(info[2], daemon_pid, 'persistent daemon must detach from its worker')
            result = self.client.call('safari.daemon.status', {'options': options})['result']
            self.assertFalse(result['isError'], result)
        finally:
            stopped = subprocess.run([BIN, 'daemon', 'stop', '--name', name, '--socket-dir', directory], capture_output=True, timeout=WAIT)
            if stopped.returncode == 0:
                shutil.rmtree(directory)
            self.assertEqual(stopped.returncode, 0,
                             f'Owned daemon fixture retained at {directory}: {stopped.stderr!r}')

    @staticmethod
    def trace(result):
        stderr = result['structuredContent']['stderr']['data']
        prefix = '[safari-browser timing] '
        return json.loads(next(line[len(prefix):] for line in stderr.splitlines() if line.startswith(prefix)))

    def test_default_reuses_worker_and_explicit_isolated_does_not(self):
        environment = dict(os.environ, SAFARI_BROWSER_TRACE_TIMING='1')
        for mode in (None, 'isolated'):
            client = Client(worker_mode=mode, environment=environment)
            try:
                traces = []
                for _ in range(3):
                    result = client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result']
                    self.assertFalse(result['isError'], result)
                    traces.append(self.trace(result))
                self.assertEqual(len({row['requestID'] for row in traces}), 3)
                self.assertEqual(len({row['processID'] for row in traces}), 1 if mode is None else 3)
            finally:
                client.close()

    def test_idle_retirement_and_eof_clean_the_actual_worker(self):
        client = Client('--worker-idle-timeout=0.1', worker_mode='persistent',
                        environment=dict(os.environ, SAFARI_BROWSER_TRACE_TIMING='1'))
        try:
            first = self.trace(client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result'])['processID']
            # Not WAIT: an ignored option leaves the default of 30 s, and the worker would be gone by then as well.
            deadline = time.monotonic() + 20
            while time.monotonic() < deadline:
                info = self.process_info(first)
                if info is None or info[3].startswith('Z'):
                    break
                time.sleep(0.01)
            self.assertTrue(info is None or info[3].startswith('Z'), 'idle worker survived retirement, or the machine was too slow for this test')
            second = self.trace(client.call('safari.wait', {'positionals': {'milliseconds': '0'}})['result'])['processID']
            self.assertNotEqual(first, second)
            client.close()
            info = self.process_info(second)
            self.assertTrue(info is None or info[3].startswith('Z'), 'idle worker survived host EOF, or the machine was too slow for this test')
        finally:
            client.close()

    def test_worker_identity_guard_and_hidden_entry(self):
        env = dict(os.environ, SAFARI_BROWSER_MCP_IMAGE_ID='different-build', SAFARI_BROWSER_MCP_DIRECT='1')
        child = subprocess.run([BIN, '__mcp-exec', 'wait', '0'], env=env, capture_output=True, timeout=WAIT)
        self.assertNotEqual(child.returncode, 0)
        self.assertIn(b'executable changed', child.stderr)
        env.pop('SAFARI_BROWSER_MCP_IMAGE_ID')
        child = subprocess.run([BIN, '__mcp-exec', 'wait', '0'], env=env, capture_output=True, timeout=WAIT)
        self.assertNotEqual(child.returncode, 0)
        self.assertIn(b'internal MCP worker', child.stderr)

if __name__ == '__main__':
    unittest.main()
