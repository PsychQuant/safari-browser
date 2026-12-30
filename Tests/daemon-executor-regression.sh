#!/bin/bash
# Safari-free #130 regression: a cached arithmetic script must not make the
# next delay hang. Both the production daemon and the production CompileCache
# run in disposable child processes with an external wall-clock watchdog.
set -euo pipefail
TASK_REPO="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$TASK_REPO" "${SAFARI_BROWSER_BIN:-$TASK_REPO/.build/debug/safari-browser}" <<'PY'
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import threading

repo = Path(sys.argv[1])
binary = Path(sys.argv[2]).resolve()
if not binary.is_file():
    raise SystemExit(f"FAIL: build the binary first: {binary}")

def run_bounded(args, *, timeout, label):
    try:
        result = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired as error:
        raise AssertionError(f"{label}: exceeded {timeout} s") from error
    assert result.returncode == 0, f"{label}: {result.stdout}\n{result.stderr}"
    return result.stdout

with tempfile.TemporaryDirectory(prefix="sb-executor-") as directory:
    name = "regression"
    socket_path = str(Path(directory, f"safari-browser-{name}.sock"))
    # __serve alone creates no Safari windows and executes no Safari scripts.
    daemon = subprocess.Popen(
        [str(binary), "daemon", "__serve", "--name", name, "--socket-dir", directory],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    try:
        deadline = time.monotonic() + 3
        while not os.path.exists(socket_path):
            assert daemon.poll() is None, "daemon exited before binding its socket"
            assert time.monotonic() < deadline, "daemon startup exceeded 3 s"
            time.sleep(0.01)

        def request(source, request_id):
            started = time.monotonic()
            # This external client has a deadline even if the Swift executor
            # stops making progress. Closing it never triggers CLI fallback.
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
                connection.settimeout(3)
                connection.connect(socket_path)
                reader = connection.makefile("rb")
                handshake = json.loads(reader.readline())
                assert handshake["protocol"]["name"] == "persistent-daemon"
                connection.sendall((json.dumps({
                    "method": "applescript.execute", "params": {"source": source},
                    "requestId": request_id,
                }) + "\n").encode())
                try:
                    response = json.loads(reader.readline())
                except TimeoutError as error:
                    raise AssertionError(f"daemon script {source!r} exceeded 3 s") from error
            assert response["requestId"] == request_id, response
            assert response["result"] == {"status": "ok", "output": "42"}, response
            print(f"PASS daemon request {request_id}: {time.monotonic() - started:.3f} s", flush=True)

        for iteration in range(3):
            request("return 42", iteration * 2 + 1)
            request("delay 0.3\nreturn 42", iteration * 2 + 2)
        # #141: the real __serve process retains its five-second deadline
        # even with MainActor occupied by synchronous AppleScript execution.
        sent = threading.Event()
        replies = []
        def blocked_request():
            try:
                with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
                    connection.settimeout(8)
                    connection.connect(socket_path)
                    reader = connection.makefile("rb")
                    json.loads(reader.readline())
                    connection.sendall((json.dumps({
                        "method": "applescript.execute",
                        "params": {"source": "delay 30\nreturn 42"}, "requestId": 141,
                    }) + "\n").encode())
                    sent.set()
                    replies.append(reader.readline())
            except (OSError, ValueError) as error:
                replies.append(error)
        worker = threading.Thread(target=blocked_request, daemon=True)
        worker.start()
        assert sent.wait(2), "blocking request was not sent"
        time.sleep(0.3)
        # #474: the status, with the number of compiled scripts, does not wait for the script that is running.
        started = time.monotonic()
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
            connection.settimeout(2)
            connection.connect(socket_path)
            reader = connection.makefile("rb")
            json.loads(reader.readline())
            connection.sendall(b'{"method":"daemon.status","params":{},"requestId":140}\n')
            reply = json.loads(reader.readline())
            assert reply.get("requestId") == 140 and reply["result"]["preCompiledCount"] >= 2, reply
        assert not replies, "the blocked script had ended already"
        print(f"PASS status during blocked AppleScript: {time.monotonic() - started:.3f} s", flush=True)
        started = time.monotonic()
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
            connection.settimeout(2)
            connection.connect(socket_path)
            reader = connection.makefile("rb")
            json.loads(reader.readline())
            connection.sendall(b'{"method":"daemon.shutdown","params":{},"requestId":142}\n')
            reply = json.loads(reader.readline())
            assert reply.get("requestId") == 142 and "result" in reply, reply
        daemon.wait(timeout=6.5)
        elapsed = time.monotonic() - started
        assert daemon.returncode == 0, daemon.returncode
        worker.join(timeout=2)
        assert not worker.is_alive(), "in-flight caller did not finish on shutdown"
        assert replies, "missing cancellation/EOF outcome"
        print(f"PASS production shutdown during blocked AppleScript: {elapsed:.3f} s", flush=True)
    finally:
        daemon.terminate()
        try:
            daemon.wait(timeout=2)
        except subprocess.TimeoutExpired:
            daemon.kill()
            daemon.wait(timeout=2)

    # Compile the actual production source with a minimal executable test
    # entry point. No copy of CompileCache and no test-only production API.
    # Keeping this outside XCTest prevents an off-main NSAppleScript deadlock
    # from pinning the entire unit-test process after this regression returns.
    harness = Path(directory, "CacheHarness.swift")
    harness.write_text(r'''
import Foundation

/// The cache asks this before it runs a script. Nobody gives a request up here.
enum DaemonRequestContext { static func checkStillWanted() throws {} }

@main struct CacheHarness {
    static func main() async throws {
        let cache = PreCompiledScripts.CompileCache()
        try await Task.detached {
            for _ in 0..<3 {
                for source in ["return 42", "delay 0.3\nreturn 42"] {
                    let result = try await cache.execute(source: source)
                    guard result.stringValue == "42" else {
                        fatalError("unexpected execution result")
                    }
                }
            }
            let count = await cache.cacheCount
            guard count == 2 else { fatalError("cacheCount=\(count), expected 2") }
            print("PASS production CompileCache: 6 executions, cacheCount=2")
        }.value
    }
}
''')
    executable = str(Path(directory, "cache-harness"))
    run_bounded([
        "swiftc", "-swift-version", "6", "-parse-as-library",
        str(repo / "Sources/SafariBrowser/Daemon/PreCompiledScripts.swift"),
        str(repo / "Sources/SafariBrowser/Utilities/PerformanceTrace.swift"),
        str(repo / "Sources/SafariBrowser/Utilities/AppleScriptSourceForm.swift"),
        str(harness), "-o", executable,
    ], timeout=30, label="compile cache harness")
    print(run_bounded([executable], timeout=5, label="cached sequence").strip())
PY
