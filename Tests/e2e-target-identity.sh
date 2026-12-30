#!/bin/bash
# E2E tests for #79: identity-anchored target resolution.
#
# Reproduces the #79 live incident deterministically: a multi-round-trip
# `js --url` command runs while Safari's window z-order churns underneath
# it. Pre-#79 the frozen positional ref (`tab T of window N`) followed the
# z-order and dispatched JS into whatever tab moved into that position
# (cross-tab injection / silent wrong result). Post-#79 the ref is
# `tab T of window id W` — immune to z-order — plus an in-script URL guard
# and a bounded re-resolve retry.
#
# Non-interference: the z-order churn raises ONLY the two windows this
# suite opens itself (addressed by their stable window ids), never the
# user's own windows.
#
# Requires: Safari running, binary at ~/bin/safari-browser
# Override binary: SAFARI_BROWSER_BIN=.build/debug/safari-browser
set -u

SB="${SAFARI_BROWSER_BIN:-$HOME/bin/safari-browser}"
# Its window opens in whichever profile Safari picks, so a preferred one must not count (#287).
export SAFARI_BROWSER_PROFILE=
FIXDIR="$(cd "$(dirname "$0")" && pwd)/Fixtures"
# Of this run only: with every profile looked at, a tab of somebody else can show the same page.
URL_A="test-page.html?run=$$-$RANDOM"           # title: Safari Browser Test Page
URL_B="csp-strict-page.html?run=$$-$RANDOM"     # title: CSP Strict Test Page
PAGE_A="file://$FIXDIR/$URL_A"
PAGE_B="file://$FIXDIR/$URL_B"
PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); echo "  ✓ $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  ✗ $1: $2"; }

# Close every tab with an address of this run. --first-match closes one
# candidate per iteration. No other tab has such an address, not even one
# with the same page from an earlier run, which stays open.
close_all() {
    local pattern="$1"
    for i in 1 2 3 4 5 6 7 8 9 10; do
        $SB close --url "$pattern" --first-match 2>/dev/null || return 0
        sleep 0.3
    done
}
cleanup() {
    close_all "$URL_A"
    close_all "$URL_B"
}
trap cleanup EXIT

echo "=== safari-browser target-identity E2E Tests (#79) ==="
echo ""

# Look up the stable id of OUR window by its fixture URL — immune to
# z-order/timing (a `window 1` read can race the window animation and
# return the wrong window's id).
window_id_for() {
    osascript -e "tell application \"Safari\"
        repeat with w in windows
            repeat with t in tabs of w
                set u to URL of t
                if u is not missing value then
                    if u contains \"$1\" then return id of w
                end if
            end repeat
        end repeat
        return \"\"
    end tell"
}

# Whether no window shows the page any more. A question that Safari did not answer is not a yes (#582). It is asked
# again, because another tab that closes while they are looked at ends the question with an error as well.
is_closed() {
    local id
    for _ in 1 2 3; do
        if id=$(window_id_for "$1"); then [ -z "$id" ]; return; fi
        sleep 0.5
    done
    return 1
}

# Two dedicated windows, so z-order churn never touches user windows.
$SB open --foreground --new-window --allow-unscoped-window "$PAGE_A" 2>/dev/null || { echo "FATAL: cannot open window A"; exit 1; }
sleep 2
$SB open --foreground --new-window --allow-unscoped-window "$PAGE_B" 2>/dev/null || { echo "FATAL: cannot open window B"; exit 1; }
sleep 2
WID_A=$(window_id_for "$URL_A")
WID_B=$(window_id_for "$URL_B")
if [ -z "$WID_A" ] || [ -z "$WID_B" ] || [ "$WID_A" = "$WID_B" ]; then
    echo "FATAL: expected two distinct test windows, got A='$WID_A' B='$WID_B'"
    exit 1
fi
echo "test windows: A=id $WID_A (test-page), B=id $WID_B (csp-strict-page)"

# Raise one of OUR two windows every 300ms, alternating — lands mid-protocol
# for the ~6-round-trip js command. Addressed by window id: user windows are
# never touched. Fails when a window was not raised: a check that passes then says nothing about raised windows (#582).
churn() {
    local missed=0
    for i in 1 2 3 4 5 6 7 8; do
        if [ $((i % 2)) -eq 0 ]; then W=$WID_A; else W=$WID_B; fi
        osascript -e "tell application \"Safari\" to set index of (window id $W) to 1" >/dev/null 2>&1 || missed=1
        sleep 0.3
    done
    return $missed
}

echo "## baseline (no churn)"
T=$($SB js "document.title" --url "$URL_A")
if [ "$T" = "Safari Browser Test Page" ]; then
    pass "js resolves target by URL"
else
    fail "js resolves target by URL" "got: $T"
fi

echo "## multi-roundtrip js under z-order churn (the #79 incident)"
churn & CHURN_PID=$!
T=$($SB js "var t = document.title; return t;" --url "$URL_A")
wait $CHURN_PID; CHURNED=$?
if [ "$CHURNED" -eq 0 ] && [ "$T" = "Safari Browser Test Page" ]; then
    pass "js statement body hits the ORIGINAL tab despite z-order churn"
else
    fail "js statement body hits the ORIGINAL tab despite z-order churn" "windows raised: exit $CHURNED, got: $T"
fi

churn & CHURN_PID=$!
T=$($SB js --large "document.title" --url "$URL_B")
wait $CHURN_PID; CHURNED=$?
if [ "$CHURNED" -eq 0 ] && [ "$T" = "CSP Strict Test Page" ]; then
    pass "js --large chunked read hits the ORIGINAL tab despite z-order churn"
else
    fail "js --large chunked read hits the ORIGINAL tab despite z-order churn" "windows raised: exit $CHURNED, got: $T"
fi

echo "## cross-target discrimination under churn"
churn & CHURN_PID=$!
TA=$($SB js "document.title" --url "$URL_A")
TB=$($SB js "document.title" --url "$URL_B")
wait $CHURN_PID; CHURNED=$?
if [ "$CHURNED" -eq 0 ] && [ "$TA" = "Safari Browser Test Page" ] && [ "$TB" = "CSP Strict Test Page" ]; then
    pass "two interleaved targets each get their own tab's result"
else
    fail "two interleaved targets each get their own tab's result" "windows raised: exit $CHURNED, A: $TA / B: $TB"
fi

echo "## dangle → bounded retry (#78 smoke)"
# Close and reopen window B, then target it immediately without settling —
# pre-#79 this raced -1719 (resolve-then-execute gap). The built-in bounded
# retry must absorb the transient: NO manual second attempt (verify finding:
# an escape-hatch retry here would mask a broken auto-retry). A failure on
# the first invocation is a test failure.
$SB close --url "$URL_B" 2>/dev/null && is_closed "$URL_B" || { echo "FATAL: window B did not close"; exit 1; }
$SB open --foreground --new-window --allow-unscoped-window "$PAGE_B" 2>/dev/null || { echo "FATAL: cannot open window B again"; exit 1; }
# A page that is hidden makes `js` warn on standard error, so that is kept apart.
R=$($SB js "1+1" --url "$URL_B" 2>/tmp/sb-ti-err-$$); RC=$?
ERR=$(cat /tmp/sb-ti-err-$$); rm -f /tmp/sb-ti-err-$$
if [ "$RC" -eq 0 ] && [ "$R" = "2" ]; then
    pass "open → immediate js on --url target (auto-retry, no manual fallback)"
else
    fail "open → immediate js on --url target (auto-retry, no manual fallback)" "rc=$RC got: $R / $ERR"
fi

echo "## missing-target fail-closed: no silent wrong-tab result"
# Scope note (verify finding): this exercises the RESOLUTION-miss path
# (target gone before resolve), not the mid-command guard trip — the
# latter needs sub-roundtrip timing injection and is pinned by unit tests
# on urlGuardClause / isTargetDangleError instead.
$SB close --url "$URL_B" 2>/dev/null && is_closed "$URL_B" || { echo "FATAL: window B did not close"; exit 1; }
OUT=$($SB js "document.title" --url "$URL_B" 2>/tmp/sb-ti-err-$$); RC=$?
ERR=$(cat /tmp/sb-ti-err-$$); rm -f /tmp/sb-ti-err-$$
# Its own error: another failure says nothing about the missing target.
if [ "$RC" -ne 0 ] && [ -z "$OUT" ] && echo "$ERR" | grep -q "^\(Error: \)\?No Safari document matches"; then
    pass "missing target errors instead of answering from another tab"
else
    fail "missing target errors instead of answering from another tab" "rc=$RC got: $OUT / $ERR"
fi

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
