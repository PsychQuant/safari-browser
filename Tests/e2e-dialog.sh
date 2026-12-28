#!/bin/bash
# e2e-dialog.sh — #126: a blocking dialog is announced on the FIRST line of
# stderr by every targeting command; read-only AppleScript commands still
# succeed; JavaScript refuses at once instead of waiting for the 30 s
# osascript timeout; and the daemon path behaves the same.
#
# Stages its own dialog: opens Tests/Fixtures/dialog-test.html in a new tab
# (URL carries a run nonce so every command below is locked to that tab),
# arms an alert through `js` behind a setTimeout, then exercises the
# commands. The delay is generous (6 s): one `js` invocation is four or five
# osascript round-trips (preset globals, run, read length, read result,
# cleanup — JsCommand.swift), and an alert that opens between two of them
# lands the rest on the 30 s timeout path. Only a dialog in OUR tab's window
# — as reported by the entry probe on the nonce-locked target — is ever
# dismissed, never anybody else's. Ownership is independently anchored to
# the active fixture URL in the warned window, even when the text is readable.
# Background-tab invisibility is #131. If a dialog is already up anywhere in Safari the
# test skips: `dialog list` refuses to pick one of several, and the test could
# not tell whose it would be pressing.
#
# Safari renders a JavaScript alert only while its tab is the window's active
# tab; in a background tab the alert is pending and invisible (JavaScript is
# still frozen), so there is no dialog element for anyone to find. The test
# therefore focuses the fixture tab before arming and again before listing.
#
# Requires: Safari running; Accessibility granted to $SAFARI_BROWSER_BIN (the
# probe is an AX read). Skips (exit 77) otherwise.
#
# Usage: SAFARI_BROWSER_BIN=.build/debug/safari-browser Tests/e2e-dialog.sh
set -u

SB="${SAFARI_BROWSER_BIN:-$HOME/bin/safari-browser}"
export SAFARI_BROWSER_PROFILE= # the window of the test is in whichever profile Safari picks (#554)
# Isolate stateless checks from a caller's existing daemon namespace.
export SAFARI_BROWSER_NAME="fixture-no-daemon-$$"
unset SAFARI_BROWSER_DAEMON
FIXTURE="file://$(cd "$(dirname "$0")" && pwd)/Fixtures/dialog-test.html"
MARK="dlg$(/usr/bin/uuidgen)" || exit 1
URL="${FIXTURE}?${MARK}"
LOCK=(--url "$MARK")
NAME="dialog-$$"                 # daemon namespace for the parity step
DIALOG_TEXT="e2e dialog ${MARK}"
# A broken clock must fail before any Safari interaction or arithmetic.
command -v python3 >/dev/null 2>&1 || { echo "FAIL: python3 is required for timing" >&2; exit 1; }
now_ms() {
    local value
    value=$(python3 -c 'import time; print(time.monotonic_ns() // 1000000)') || return 1
    [[ "$value" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$value"
}
now_ms >/dev/null || { echo "FAIL: timing command did not return an integer" >&2; exit 1; }
TMP=$(mktemp -d "${TMPDIR:-/tmp}/sb-dialog.XXXXXX") || { echo "FAIL: could not create temporary directory" >&2; exit 1; }
FIXTURE_OPENED=0
PASS=0
FAIL=0
SKIP=0

pass() { PASS=$((PASS + 1)); echo "  ✓ $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  ✗ $1"; [[ -n "${2:-}" ]] && echo "      $2"; }
skip() { SKIP=$((SKIP + 1)); echo "  ⊘ SKIP $1"; }

# Whole seconds are too coarse for a "under 3 s" bound.


# First button title in a `dialog list` listing: the line `  buttons: "A", "B"`.
dialog_button() { sed -nE 's/^ *buttons: "([^"]*)".*/\1/p' | head -1; }

owns_fixture_dialog() {
    [[ "$FIXTURE_OPENED" -eq 1 ]] || return 1
    local warning attempt
    # An AX timeout is deliberately unknown. Wait for positive ownership
    # evidence before the destructive step; never treat unknown as permission.
    for attempt in 1 2 3; do
        warning=$("$SB" get title "${LOCK[@]}" 2>&1 >/dev/null) || return 1
        if printf '%s' "$warning" | python3 "$(dirname "$0")/dialog_ownership.py" "$URL"; then
            return 0
        fi
        sleep 0.2
    done
    return 1
}

dismiss_fixture_dialog() {
    local button="$1"
    [[ -n "$button" ]] && owns_fixture_dialog || return 1
    python3 "$(dirname "$0")/dialog_ownership.py" dismiss "$SB" "$URL" "$DIALOG_TEXT" "$button" "$TMP/dismiss-attempt" "$SESSION_CHECK"
}

cleanup() {
    [[ "$FIXTURE_OPENED" -eq 1 ]] || { rm -rf "$TMP"; return; }
    SAFARI_BROWSER_NAME="$NAME" "$SB" daemon stop >/dev/null 2>&1 || true
    local button n=0
    if [[ ! -e "$TMP/dismiss-attempt" ]] && owns_fixture_dialog; then
        button=$("$SB" dialog list 2>/dev/null | dialog_button)
        dismiss_fixture_dialog "$button" >/dev/null 2>&1 || true
    fi
    # An uncertain press is never repeated. Prove the exact fixture's JS has
    # recovered before closing it; an unresolved alert keeps the fixture intact.
    local recovered
    recovered=$("$SB" js --url-exact "$URL" "1+1" 2>/dev/null)
    if [[ $? -ne 0 || "$recovered" != "2" ]]; then
        echo "Fixture retained: JavaScript recovery unconfirmed; no press retry." >&2
        return 1
    fi
    "$SB" close --url-exact "$URL" >/dev/null 2>&1 || {
        echo "Fixture cleanup not confirmed; exact URL retained." >&2
        return 1
    }
    rm -rf "$TMP"
}
finish_harness() {
    local original_status=$?
    trap - EXIT
    if ! cleanup; then
        echo "FAIL: fixture cleanup is incomplete; acceptance not granted." >&2
        [[ "$original_status" -ne 0 ]] || original_status=1
    fi
    exit "$original_status"
}
trap finish_harness EXIT

echo "=== safari-browser blocking-dialog e2e (#126) ==="
echo "Fixture: $URL"
echo ""

# ── Preflight ────────────────────────────────────────────────────────────
if ! pgrep -x Safari >/dev/null; then
    echo "  SKIP: Safari is not running. Start Safari and retry."
    exit 77
fi
if [[ ! -x "$SB" ]]; then
    echo "  SKIP: $SB is not executable. Run 'make build-debug' or 'make install'."
    exit 77
fi
SESSION_CHECK="${DIALOG_TEST_SESSION_CHECK:-$TMP/session-check}"
if [[ -z "${DIALOG_TEST_SESSION_CHECK:-}" ]]; then
    clang "$(dirname "$0")/Fixtures/session-lock.c" -framework CoreGraphics -framework CoreFoundation -o "$SESSION_CHECK" || {
        echo "FAIL: cannot build GUI-session preflight" >&2; exit 1;
    }
fi
"$SESSION_CHECK"
SESSION_STATUS=$?
case "$SESSION_STATUS" in
    0) ;;
    77) echo "SKIP: GUI session is locked or unavailable; unlock before running Safari e2e."; exit 77 ;;
    *) echo "FAIL: GUI-session preflight failed ($SESSION_STATUS)" >&2; exit 1 ;;
esac

PRE_START=$(now_ms) || exit 1
# The answer is on stdout; that a visible dialog can be missing from it is said on stderr (#326).
PRE_ERR=$(mktemp) || exit 1
PRE=$("$SB" dialog list 2>"$PRE_ERR")
PRE_EXIT=$?
PRE_NOTE=$(cat "$PRE_ERR"); rm -f "$PRE_ERR"
PRE_END=$(now_ms) || exit 1
if [[ $((PRE_END - PRE_START)) -lt 1000 ]]; then
    pass "global dialog list returns within 1 s ($((PRE_END - PRE_START)) ms)"
else
    fail "global dialog list returns within 1 s" "took $((PRE_END - PRE_START)) ms"
fi
if [[ "$PRE_EXIT" -ne 0 ]]; then
    if [[ "$PRE_NOTE" == *"Accessibility permission required"* || "$PRE_NOTE" == *"native dialog candidates were found"* ]]; then
        echo "SKIP: dialog inspection unavailable or multiple dialogs present: $PRE_NOTE"
        exit 77
    fi
    echo "FAIL: dialog list exited $PRE_EXIT: $PRE_NOTE" >&2
    exit 1
fi
if [[ "$PRE" == "blocking dialog present"* ]]; then
    echo "SKIP: a dialog already exists; this test only dismisses its own."
    exit 77
fi
if [[ "$PRE" != "no blocking dialog found" ]]; then
    echo "FAIL: unexpected dialog list output: $PRE" >&2
    exit 1
fi

# ── Setup ────────────────────────────────────────────────────────────────
# Reject older builds before creating any fixture: a caller precheck alone
# cannot bind ownership at the production press boundary.
DISMISS_HELP=$("$SB" dialog dismiss --help 2>&1) || exit 1
if [[ "$DISMISS_HELP" != *"--expect-window-id"* || "$DISMISS_HELP" != *"--expect-message"* ]]; then
    echo "FAIL: guarded dialog dismissal is required; build the current branch." >&2
    exit 1
fi
WIN=$("$SB" open "$URL" --new-window --allow-unscoped-window --foreground 2>/dev/null) || exit 1
# Without these flags a command would be for whatever window is open, and with several it is refused (#287).
[[ "$WIN" =~ ^--window-id\ [0-9]+\ --tab-in-window\ [0-9]+$ ]] || { echo "the test page did not open in a window of its own"; exit 1; }
WIN=${WIN%% --tab-in-window*}
FIXTURE_OPENED=1
sleep 2
GOT=$("$SB" get url "${LOCK[@]}" 2>/dev/null)
if echo "$GOT" | grep -q "$MARK"; then
    pass "fixture open, locked by nonce"
else
    fail "fixture open" "got: $GOT"
    exit 1
fi

echo "## Before the dialog"
ERR=$("$SB" get title "${LOCK[@]}" 2>&1 >/dev/null)
if echo "$ERR" | grep -q "BLOCKING DIALOG"; then
    fail "no warning while nothing is in the way" "$ERR"
else
    pass "no warning while nothing is in the way"
fi

echo "## Arm"
"$SB" tab focus "${LOCK[@]}" >/dev/null 2>&1 || true
VIS=$("$SB" js "${LOCK[@]}" "document.visibilityState" 2>/dev/null)
if [[ "$VIS" == *visible* ]]; then
    pass "fixture tab is the visible tab of its window (an alert in a background tab is never rendered)"
else
    fail "fixture tab is visible" "visibilityState=$VIS — tab focus did not take; aborting before arming an invisible alert"
    exit 1
fi
ARMED=$("$SB" js "${LOCK[@]}" "(setTimeout(function(){ alert('$DIALOG_TEXT'); }, 6000), 'armed')" 2>"$TMP/arm.err")
ARM_EXIT=$?
if [[ "$ARM_EXIT" -eq 0 && "$ARMED" == *armed* ]]; then
    pass "alert armed through js (js returned before it opened)"
else
    fail "alert armed" "exit=$ARM_EXIT stdout=$ARMED stderr=$(cat "$TMP/arm.err")"
    exit 1
fi
sleep 7

# ── 1. Read-only AppleScript command: succeeds, warns FIRST on stderr ────
echo "## Read-only command with the dialog up"
T0=$(now_ms) || { fail "timing failed"; exit 1; }
"$SB" get title "${LOCK[@]}" >"$TMP/title.out" 2>"$TMP/title.err"
TITLE_EXIT=$?
T1=$(now_ms) || { fail "timing failed"; exit 1; }
FIRST=$(head -1 "$TMP/title.err")
if [[ "$TITLE_EXIT" -eq 0 ]] && grep -q "Dialog Test Page" "$TMP/title.out"; then
    pass "get title still succeeds: exit 0, title on stdout"
else
    fail "get title still succeeds" "exit=$TITLE_EXIT stdout=$(cat "$TMP/title.out") stderr=$(cat "$TMP/title.err")"
fi
if [[ "$FIRST" == *"$DIALOG_TEXT"* ]]; then
    pass "entry warning includes the alert body (#127)"
else
    fail "entry warning includes the alert body" "$FIRST"
fi
if [[ "$FIRST" == *"BLOCKING DIALOG"* ]]; then
    pass "stderr FIRST line names the dialog"
else
    fail "stderr first line names the dialog" "first line was: '$FIRST'"
fi
if [[ "$FIRST" == *'buttons: "'* ]]; then
    pass "warning names the dialog's buttons"
else
    fail "warning names the dialog's buttons" "$FIRST"
fi
if [[ "$FIRST" == *"dialog list"* ]]; then
    pass "warning points at 'safari-browser dialog list'"
else
    fail "warning points at dialog list" "$FIRST"
fi
echo "      get title wall clock with the dialog up: $((T1 - T0)) ms"

# #135: assert the AX probe cost, excluding target resolution and process startup.
SAFARI_BROWSER_DIALOG_PROBE_DEBUG=1 "$SB" get title "${LOCK[@]}" >"$TMP/debug.out" 2>"$TMP/debug.err"
if python3 - "$TMP/debug.err" <<'BUDGET_PY'
import re, sys
values = [int(v) for v in re.findall(r'dialog probe: .*? (\d+) ms\b', open(sys.argv[1]).read())]
assert values, "debug did not report a timed probe"
assert sum(values) <= 200, f"command probe budget exceeded: {values}"
print(f"      AX probe measurements: {values} ms")
BUDGET_PY
then pass "command probes stay within 200 ms"
else fail "AX probe timing/budget"
fi
"$SB" tab focus "${LOCK[@]}" >"$TMP/focus.out" 2>"$TMP/focus.err"
if grep -q "BLOCKING DIALOG" "$TMP/focus.err"; then pass "native tab focus emits dialog warning"
else fail "native tab focus emits dialog warning"; fi

WINDOW=$("$SB" documents --json 2>/dev/null | python3 -c 'import json,sys; rows=[r for r in json.load(sys.stdin) if sys.argv[1] in r["url"]]; assert len(rows)==1; print(rows[0]["window"])' "$MARK")
if [[ "$WINDOW" =~ ^[1-9][0-9]*$ ]] && "$SB" tabs --window "$WINDOW" --json >"$TMP/tabs.json" 2>"$TMP/tabs.err" && grep -q "BLOCKING DIALOG" "$TMP/tabs.err" && python3 -c 'import json,sys; rows=json.load(open(sys.argv[1])); assert any(sys.argv[2] in r["url"] for r in rows)' "$TMP/tabs.json" "$MARK"; then
    pass "tabs --window warns and retains JSON output"
else fail "tabs --window warning and JSON output"; fi

# A screenshot of a window takes the capture resolver rather than the document path.
CURRENT_URL=$("$SB" get url $WIN 2>/dev/null)
if [[ "$CURRENT_URL" == *"$MARK"* ]]; then
    if "$SB" screenshot "$TMP/default-capture.png" $WIN >"$TMP/capture.out" 2>"$TMP/capture.err"; then
        if grep -q "BLOCKING DIALOG" "$TMP/capture.err" && [[ -s "$TMP/default-capture.png" ]]; then
            pass "default screenshot warns for its capture window"
        else fail "default screenshot warning"; fi
    elif grep -q "Screen Recording" "$TMP/capture.err"; then
        skip "default screenshot (Screen Recording not granted)"
    else fail "default screenshot capture" "$(cat "$TMP/capture.err")"; fi
else skip "default screenshot (its window shows another tab)"; fi

# ── 2. Opt-out ───────────────────────────────────────────────────────────
ERR=$(SAFARI_BROWSER_NO_DIALOG_PROBE=1 "$SB" get title "${LOCK[@]}" 2>&1 >/dev/null)
if echo "$ERR" | grep -q "BLOCKING DIALOG"; then
    fail "SAFARI_BROWSER_NO_DIALOG_PROBE=1 disables the probe" "$ERR"
else
    pass "SAFARI_BROWSER_NO_DIALOG_PROBE=1 disables the probe"
fi

# #136: both exec paths must preserve warning stderr and result JSON.
check_exec_dialog() {
    local label="$1" namespace="$2"
    if python3 - "$SB" "$MARK" "$namespace" <<'EXEC_PY'
import json, os, subprocess, sys
binary, marker, namespace = sys.argv[1:]
env = dict(os.environ, SAFARI_BROWSER_NAME=namespace)
env.pop("SAFARI_BROWSER_DAEMON", None)
steps = [{"cmd":"get title"}, {"cmd":"js", "args":["1+1"], "onError":"continue"}]
try:
    r = subprocess.run([binary, "exec", "--url", marker], input=json.dumps(steps),
                       text=True, capture_output=True, env=env, timeout=20)
    assert r.returncode == 1, (r.returncode, r.stderr)  # the js step fails (#558)
    rows = json.loads(r.stdout)
    assert rows[0]["status"] == "ok" and "Dialog Test Page" in rows[0]["value"], rows
    assert rows[1]["status"] == "error", rows
    assert "BLOCKING DIALOG" in r.stderr, r.stderr
    assert "[daemon fallback" not in r.stderr, r.stderr
except (AssertionError, ValueError, subprocess.TimeoutExpired) as error:
    print(f"exec dialog verification failed: {error}")
    raise SystemExit(1)
EXEC_PY
    then pass "$label: warning stderr and success/error JSON results"
    else fail "$label"
    fi
}
check_exec_dialog "stateless exec" "no-daemon-exec-$$"

# #143: explicit client flags override a daemon started with both flags on.
# Native reads remain safe even when the probe is disabled; do not execute JS
# in these opt-out cases while the fixture's dialog is open.
check_exec_probe_options() {
    local namespace="$1"
    if python3 - "$SB" "$MARK" "$namespace" <<'OPTIONS_PY'
import itertools,json,os,subprocess,sys
binary,marker,namespace=sys.argv[1:]
for disabled,debug in itertools.product([False,True],repeat=2):
    env=dict(os.environ,SAFARI_BROWSER_NAME=namespace,
             SAFARI_BROWSER_NO_DIALOG_PROBE=str(int(disabled)),
             SAFARI_BROWSER_DIALOG_PROBE_DEBUG=str(int(debug)))
    env.pop("SAFARI_BROWSER_DAEMON",None)
    r=subprocess.run([binary,"exec","--url",marker],input='[{"cmd":"get title"}]',
                     text=True,capture_output=True,env=env,timeout=20)
    rows=json.loads(r.stdout)
    assert r.returncode==0 and rows[0]["status"]=="ok",(disabled,debug,r.stderr,rows)
    assert ("BLOCKING DIALOG" in r.stderr)==(not disabled),(disabled,debug,r.stderr)
    assert ("dialog probe:" in r.stderr)==(debug and not disabled),(disabled,debug,r.stderr)
    assert "[daemon fallback" not in r.stderr,r.stderr
OPTIONS_PY
    then pass "exec probe settings: all four disabled/debug combinations ($namespace)"
    else fail "exec probe settings ($namespace)"; fi
}
check_exec_probe_options "no-daemon-options-$$"

# ── 3. Daemon parity ─────────────────────────────────────────────────────
echo "## Daemon path"
if SAFARI_BROWSER_NO_DIALOG_PROBE=1 SAFARI_BROWSER_DIALOG_PROBE_DEBUG=1 SAFARI_BROWSER_NAME="$NAME" "$SB" daemon start >"$TMP/daemon.out" 2>&1; then
    # A fresh daemon can answer the first request with an empty response and
    # the client falls back to stateless (its own warning line); retry so the
    # assertion is about the daemon path, and skip if it never answers.
    # Bounded: with a dialog up, the daemon path has been seen to hang far
    # past the client's 15 s socket timeout (pre-existing daemon behaviour,
    # #130). A hang here must not wedge this test.
    D_EXIT=124
    for attempt in 1 2 3; do
        SAFARI_BROWSER_DAEMON=1 SAFARI_BROWSER_NAME="$NAME" "$SB" get title "${LOCK[@]}" \
            >"$TMP/daemon-title.out" 2>"$TMP/daemon-title.err" &
        D_PID=$!
        for _ in $(seq 1 40); do kill -0 "$D_PID" 2>/dev/null || break; sleep 0.5; done
        if kill -0 "$D_PID" 2>/dev/null; then
            kill "$D_PID" 2>/dev/null; wait "$D_PID" 2>/dev/null
            D_EXIT=124
            break
        fi
        wait "$D_PID"; D_EXIT=$?
        grep -q '\[daemon fallback' "$TMP/daemon-title.err" || break
        sleep 0.5
    done
    D_ERR=$(cat "$TMP/daemon-title.err")
    D_FIRST=$(echo "$D_ERR" | head -1)
    if [[ "$D_EXIT" -eq 124 ]]; then
        fail "daemon parity exceeded 20 s (#130 regression)"
    elif [[ "$D_ERR" == *"[daemon fallback"* ]]; then
        fail "daemon parity unexpectedly fell back: $D_FIRST"
    elif [[ "$D_EXIT" -eq 0 && "$D_FIRST" == *"BLOCKING DIALOG"* ]] && grep -q "Dialog Test Page" "$TMP/daemon-title.out"; then
        pass "daemon path: same first-line warning, same stdout, exit 0"
    else
        fail "daemon parity" "exit=$D_EXIT first='$D_FIRST' stdout=$(cat "$TMP/daemon-title.out")"
    fi
    check_exec_dialog "daemon exec request 1" "$NAME"
    check_exec_dialog "daemon exec request 2" "$NAME"
    check_exec_probe_options "$NAME"
    SAFARI_BROWSER_NAME="$NAME" "$SB" daemon stop >/dev/null 2>&1 || true
else
    skip "daemon parity (daemon start failed: $(head -1 "$TMP/daemon.out"))"
fi

# ── 4. JavaScript refuses fast ───────────────────────────────────────────
echo "## JavaScript with the dialog up"
T0=$(now_ms) || { fail "timing failed"; exit 1; }
JS_OUT=$("$SB" js "${LOCK[@]}" "1+1" 2>"$TMP/js.err")
JS_EXIT=$?
T1=$(now_ms) || { fail "timing failed"; exit 1; }
JS_MS=$((T1 - T0))
if [[ "$JS_EXIT" -ne 0 ]]; then
    pass "js exits non-zero"
else
    fail "js exits non-zero" "exit=0 stdout=$JS_OUT"
fi
if [[ "$JS_MS" -lt 3000 ]]; then
    pass "js fails fast: ${JS_MS} ms (osascript's own timeout is 30 s)"
else
    fail "js fails fast" "took ${JS_MS} ms"
fi
if grep -qi "dialog" "$TMP/js.err"; then
    pass "js error names the dialog"
else
    fail "js error names the dialog" "$(cat "$TMP/js.err")"
fi

# ── 5. list → dismiss by name → back to normal ───────────────────────────
echo "## Recovery"
"$SB" tab focus "${LOCK[@]}" >/dev/null 2>&1 || true
LIST_START=$(now_ms) || exit 1
LISTING=$("$SB" dialog list 2>&1)
LIST_END=$(now_ms) || exit 1
if [[ $((LIST_END - LIST_START)) -lt 1000 ]]; then
    pass "global dialog list with alert returns within 1 s ($((LIST_END - LIST_START)) ms)"
else
    fail "global dialog list with alert returns within 1 s" "took $((LIST_END - LIST_START)) ms"
fi
if [[ "$LISTING" == *"$DIALOG_TEXT"* ]]; then
    pass "dialog list includes the alert body (#127)"
else
    fail "dialog list includes the alert body" "$LISTING"
fi
BTN=$(echo "$LISTING" | dialog_button)
if [[ -n "$BTN" ]]; then
    pass "dialog list shows a dialog with a button (\"$BTN\")"
else
    fail "dialog list shows the dialog" "$LISTING"
fi
if [[ -n "$BTN" ]] && dismiss_fixture_dialog "$BTN" >"$TMP/dismiss.out" 2>&1; then
    pass "dialog dismiss --button \"$BTN\""
else
    fail "dialog dismiss" "$(cat "$TMP/dismiss.out" 2>/dev/null)"
fi
if grep -Fq "$DIALOG_TEXT" "$TMP/dismiss.out"; then
    pass "dismiss preamble includes the alert body (#127)"
else
    fail "dismiss preamble includes the alert body" "$(cat "$TMP/dismiss.out" 2>/dev/null)"
fi
sleep 0.5
AFTER=$(SAFARI_BROWSER_DIALOG_PROBE_DEBUG=1 "$SB" js "${LOCK[@]}" "1+1" 2>"$TMP/after.err")
AFTER_EXIT=$?
if [[ "$AFTER_EXIT" -eq 0 && "$AFTER" == *2* ]]; then
    pass "js works again after dismissal"
else
    fail "js works again after dismissal" "exit=$AFTER_EXIT stdout=$AFTER stderr=$(cat "$TMP/after.err")"
fi
if python3 - "$TMP/after.err" <<'JS_BUDGET_PY'
import re,sys
values=[int(v) for v in re.findall(r'dialog probe: .*? (\d+) ms\b',open(sys.argv[1]).read())]
assert values and sum(values)<=200, f"JS command probe budget: {values}"
print(f"      JS command total probe cost: {sum(values)} ms ({values})")
JS_BUDGET_PY
then pass "JS command cumulative probe cost stays within 200 ms"
else fail "JS command cumulative probe budget"; fi
ERR=$("$SB" get title "${LOCK[@]}" 2>&1 >/dev/null)
if echo "$ERR" | grep -q "BLOCKING DIALOG"; then
    fail "no warning after dismissal" "$ERR"
else
    pass "no warning after dismissal"
fi

echo ""
echo "=== Results: $PASS passed, $FAIL failed, $SKIP skipped ==="
if [[ "$FAIL" -gt 0 ]]; then
    exit 1
fi
if [[ "$SKIP" -gt 0 ]]; then
    exit 77
fi
