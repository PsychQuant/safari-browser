#!/bin/bash
# E2E tests for `tab focus` — switch the active tab by target (#45).
#
# Requires: Safari running. Drives a real window with two tabs and asserts
# the AppleScript `set current tab` actually fronts the resolved tab (the one
# runtime effect the unit layer can't confirm — pickNativeTarget resolution is
# unit-tested; the live tab switch is not).
#
# Usage:
#   make test-tab-focus
#   ./Tests/e2e-tab-focus.sh            # uses ~/bin/safari-browser
#   SAFARI_BROWSER_BIN=.build/debug/safari-browser ./Tests/e2e-tab-focus.sh
#
# ⚠ BINARY CURRENCY: the default ~/bin/safari-browser is whatever `make install`
# last wrote — it can be weeks stale and predate the feature under test (a stale
# binary routes `tab focus` to the legacy `tab switch` default and exits 64).
# To exercise CURRENT source, run against the freshly-built debug binary:
#   SAFARI_BROWSER_BIN=.build/debug/safari-browser ./Tests/e2e-tab-focus.sh
#
# ISOLATION: every fixture URL carries a run-unique nonce (PID), and an EXIT
# trap closes exactly this run's tabs even on mid-script failure — so leftover
# tabs can never accumulate and trigger a (correct) ambiguousWindowMatch. The
# nonce also means concurrent / repeated runs never collide.
#
# Non-interference note: this opens a NEW Safari window for the test and closes
# its tabs at the end; it does not touch your existing windows' tab selection.
set -u

SB="${SAFARI_BROWSER_BIN:-$HOME/bin/safari-browser}"
export SAFARI_BROWSER_PROFILE= # the window of the test is in whichever profile Safari picks (#554)
FIXTURE="file://$(cd "$(dirname "$0")" && pwd)/Fixtures/test-page.html"
PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); echo "  ✓ $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  ✗ $1"; [[ -n "${2:-}" ]] && echo "      $2"; }

if [[ ! -x "$SB" ]]; then echo "SKIP: binary not found: $SB (run 'make install' or set SAFARI_BROWSER_BIN)"; exit 77; fi

echo "=== safari-browser \`tab focus\` E2E (#45) ==="
echo "Binary: $SB"
echo ""

# Run-unique marker. PID is stable within the run and distinct across runs, so
# a crashed prior run's tabs (different PID) can never collide with this one. It has an end of its own: the
# address is looked for as a part, and the mark of run 123 would be in that of run 1234 as well (#582).
NONCE="sbtf-$$-$RANDOM-"
MARK_A="${NONCE}AAA"
MARK_B="${NONCE}BBB"
URL_A="${FIXTURE}?${MARK_A}"
URL_B="${FIXTURE}?${MARK_B}"

# Close every tab THIS run created (matched by the run-unique nonce). Loop
# because each `close` removes one tab; the nonce guarantees we never touch an
# unrelated tab. Registered on EXIT so a mid-script failure still cleans up —
# this is what prevents the accumulation that otherwise turns the next run's
# setup ambiguous.
cleanup() {
    local n=0
    while "$SB" close --url "$NONCE" --first-match >/dev/null 2>&1; do
        n=$((n + 1)); [ "$n" -gt 20 ] && break
    done
}
trap cleanup EXIT
cleanup  # defensive pre-clean (belt & braces; nonce should make this a no-op)

# Open a fresh window with tab A, then add tab B in the SAME window.
# Run-unique nonces → exact-match focus-existing won't collapse them, so we
# genuinely get two separate tabs.
WIN=$("$SB" open "$URL_A" --new-window --allow-unscoped-window --foreground 2>/dev/null); sleep 1.5
# Without these flags a command would be for whatever window is open, and with several it is refused (#287).
[[ "$WIN" =~ ^--window-id\ [0-9]+\ --tab-in-window\ [0-9]+$ ]] || { echo "the test page did not open in a window of its own"; exit 1; }
WIN=${WIN%% --tab-in-window*}
"$SB" open "$URL_B" --new-tab $WIN --foreground >/dev/null 2>&1; sleep 1.5

# After opening B with --new-tab, B should be the current tab.
CUR=$("$SB" get url $WIN 2>/dev/null || true)
if [[ "$CUR" == *"$MARK_B"* ]]; then
    pass "setup: tab B is current after --new-tab"
else
    echo "SKIP: setup did not land on tab B (got: $CUR) — window/tab state unexpected; aborting"
    exit 77
fi

# `tab focus` to the tab with this mark. Sets CUR to the address of the current tab after it, and answers with 0 only
# when the command succeeded and that tab is the current one: a check after it stands on both (#582).
focus() {
    local rc=0
    "$SB" tab focus --url "$1" >/dev/null 2>&1 || rc=$?
    sleep 1
    CUR=$("$SB" get url $WIN 2>/dev/null) || CUR="(not read)"
    [[ "$rc" -eq 0 ]] || { CUR="$CUR, tab focus exit $rc"; return 1; }
    [[ "$CUR" == *"$1"* ]]
}

echo "## tab focus --url switches the active tab (no navigation)"
if focus "$MARK_A"; then
    pass "tab focus --url switches to A"
else
    fail "tab focus did not switch to A" "current url: $CUR"
fi

# Switch back to B by URL — confirms it's a real switch, not a one-way fluke.
ON_B=""
if focus "$MARK_B"; then
    pass "tab focus --url switches back to B"; ON_B=1
else
    fail "tab focus did not switch back to B" "current url: $CUR"
fi

echo "## idempotent — focusing the already-current tab is a no-op (exit 0)"
if [[ -z "$ON_B" ]]; then
    fail "tab focus on the current tab was not tried, because B is not the current one"
elif focus "$MARK_B"; then
    pass "tab focus on already-current tab exits 0 and stays there"
else
    fail "tab focus idempotent no-op should exit 0 and stay" "current url: $CUR"
fi

echo "## state-preservation: no re-navigation (form/scroll survive)"
# Set a JS marker on tab A, switch away and back, confirm it survives — proving
# `set current tab` did NOT reload the tab (the whole point vs open --replace-tab).
# The script in the page is asked for by the address, so it would answer from A also when a switch had failed.
MARKER="(not asked)"
if ! focus "$MARK_A"; then
    fail "tab focus did not switch to A before the round trip" "current url: $CUR"
elif ! "$SB" js "window.__sbTabFocusMarker = 'survived'" --url "$MARK_A" >/dev/null 2>&1; then
    fail "the marker was not set in tab A"
elif ! focus "$MARK_B"; then
    fail "tab focus did not leave tab A" "current url: $CUR"
elif ! focus "$MARK_A"; then
    fail "tab focus did not come back to tab A" "current url: $CUR"
elif ! MARKER=$("$SB" js "window.__sbTabFocusMarker || 'LOST'" --url "$MARK_A" 2>/dev/null); then
    fail "the marker was not read from tab A"
elif [[ "$MARKER" == *"survived"* ]]; then
    pass "JS state survives tab focus round-trip (no reload)"
else
    fail "tab focus appears to have reloaded the tab (marker lost)" "got: $MARKER"
fi

# Tabs are closed by the EXIT trap (cleanup), which matches on the run nonce.

echo ""
echo "───────────────────────────────────────────────"
echo "tab focus E2E: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]] && exit 0 || exit 1
