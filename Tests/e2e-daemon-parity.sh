#!/bin/bash
# e2e-daemon-parity.sh — Task 10.2 integration test
#
# Asserts that daemon mode and stateless mode produce byte-identical stdout
# and matching exit codes for:
#   1. `documents`           — enumerate all Safari windows/tabs
#   2. `get url`              — URL of default (first) document
#   3. `get title`            — title of default document
#   4. `--url <pattern>` hit  — a unique URL match
#   5. `--url <pattern>` miss — the stateless path produces the same
#                                documentNotFound error shape
#
# The ambiguousWindowMatch simulation (spec §10.2) requires two tabs whose
# URLs share a substring. We open two DISTINCT run-nonced fixture URLs
# (?<nonce>=A and ?<nonce>=B) — distinct so the human-emulation `open` can't
# focus-existing-collapse them into one tab (the bug that made this case flaky:
# re-opening the SAME url was a focus no-op, leaving a single tab and no
# ambiguity), sharing the nonce so `--url <nonce>` matches exactly both.
#
# Requires:
#   - Safari running
#   - binary installed at ~/bin/safari-browser
#
# Usage:
#   Tests/e2e-daemon-parity.sh
#
# Exit code 0 on parity, non-zero if any command diverges.
set -u

# Binary under test: override with SAFARI_BROWSER_BIN=.build/debug/safari-browser
# to exercise current source (the default ~/bin build can be weeks-stale).
SB="${SAFARI_BROWSER_BIN:-$HOME/bin/safari-browser}"
export SAFARI_BROWSER_PROFILE= # the window of the test is in whichever profile Safari picks (#554)
NAME="parity-$$"
FIXTURE="file://$(cd "$(dirname "$0")" && pwd)/Fixtures/test-page.html"

# Run-unique marker: makes the two duplicate tabs genuinely distinct URLs (so
# the human-emulation `open` can't focus-existing-collapse them) while sharing a
# substring that matches EXACTLY this run's tabs — immune to leftover fixture
# tabs from other runs perturbing the match count. It has an end of its own, so that the mark of run 123 is not
# in that of run 1234 (#582).
MARK="dpar-$$-$RANDOM-"
URL_A="${FIXTURE}?${MARK}A"
URL_B="${FIXTURE}?${MARK}B"
PASS=0
FAIL=0
DAEMON_ERR=$(mktemp "${TMPDIR:-/tmp}/parity-daemon-err.XXXXXX")
STATELESS_ERR=$(mktemp "${TMPDIR:-/tmp}/parity-stateless-err.XXXXXX")

pass() { PASS=$((PASS + 1)); echo "  ✓ $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  ✗ $1"; [[ -n "${2:-}" ]] && echo "      $2"; }

cleanup() {
    SAFARI_BROWSER_NAME="$NAME" "$SB" daemon stop 2>/dev/null || true
    rm -f "$DAEMON_ERR" "$STATELESS_ERR"
    # Close exactly this run's tabs, matched by the run nonce. (The old
    # --url-endswith "test-page.html" never matched the ?<nonce>=A query suffix,
    # so it leaked a fixture tab every run — the accumulation that eventually
    # made even a clean run start out ambiguous.) Loop: each close removes one.
    local n=0
    while "$SB" close --url "$MARK" --first-match >/dev/null 2>&1; do
        n=$((n + 1)); [ "$n" -gt 20 ] && break
    done
}
trap cleanup EXIT

echo "=== safari-browser daemon/stateless parity ==="
echo "Fixture: $FIXTURE"
echo "Namespace: $NAME"
echo ""

# Preflight
if ! pgrep -x Safari > /dev/null; then
    echo "  SKIP: Safari is not running. Start Safari and retry."
    exit 77  # automake convention for "skipped"
fi
if [[ ! -x "$SB" ]]; then
    echo "  SKIP: $SB not installed. Run 'make install' first."
    exit 77
fi

# Setup: open tab A in its own window — single tab is enough for cases 1-4.
# Case 5 adds tab B (a distinct nonced URL) in the same window so that
# `--url <nonce>` then matches two tabs.
WIN=$("$SB" open "$URL_A" --new-window --allow-unscoped-window --foreground 2> /dev/null)
# Without these flags a command would be for whatever window is open, and with several it is refused (#287).
[[ "$WIN" =~ ^--window-id\ [0-9]+\ --tab-in-window\ [0-9]+$ ]] || { echo "the test page did not open in a window of its own"; exit 1; }
WIN=${WIN%% --tab-in-window*}
sleep 1

# Start the daemon in its own namespace so concurrent dev work on the
# default namespace is unaffected.
if ! SAFARI_BROWSER_NAME="$NAME" "$SB" daemon start > /tmp/parity-daemon-start 2>&1; then
    echo "  SKIP: daemon start failed:"
    cat /tmp/parity-daemon-start | sed 's/^/    /'
    exit 77
fi

# Compare a single command's stdout+exit in both modes.
#   $1 — test name
#   $@ — command args (without `safari-browser` prefix)
#
# Retry-on-mismatch: the daemon/stateless contract is about *same-state*
# equivalence, but a live Safari can change between the two captures (a title
# repaint, a tab finishing load, a sibling run's cleanup tab-closes still
# settling) — a false negative. A REAL parity bug diverges on every attempt
# (deterministic); a race resolves once the state holds still for one pair. So
# we retry and pass on first agreement, only reporting the last divergence.
compare_parity() {
    local name="$1"; shift
    local stateless_out stateless_exit daemon_out daemon_exit attempt

    for attempt in 1 2 3 4 5; do
        # Stateless — never touch the env; daemon would auto-route if the socket
        # existed under $NAME, so we switch to a throwaway namespace to
        # guarantee the socket doesn't exist.
        stateless_out=$(SAFARI_BROWSER_NAME="no-such-$$" "$SB" "$@" 2>"$STATELESS_ERR")
        stateless_exit=$?

        # Daemon mode opts in via the SAFARI_BROWSER_DAEMON=1 env var (the
        # supported signal — `--daemon` was never declared as an
        # ArgumentParser flag and would error at parse time).
        daemon_out=$(SAFARI_BROWSER_DAEMON=1 SAFARI_BROWSER_NAME="$NAME" "$SB" "$@" 2>"$DAEMON_ERR")
        daemon_exit=$?

        # #304: a dirty or mismatched build runs stateless even with the daemon
        # on, and both sides would then agree without the daemon being used.
        if grep -q '\[daemon fallback' "$DAEMON_ERR"; then
            fail "$name" "the daemon side did not use the daemon: $(grep -m1 '\[daemon fallback' "$DAEMON_ERR")"
            return 1
        fi

        if [[ "$stateless_exit" == "$daemon_exit" && "$stateless_out" == "$daemon_out" ]]; then
            pass "$name  (exit=$stateless_exit, ${#stateless_out} bytes)"
            SAME_OUT=$stateless_out SAME_EXIT=$stateless_exit
            return 0
        fi
        sleep 0.4  # let live state settle, then re-capture both modes
    done

    # Divergence persisted across retries → a genuine daemon/stateless bug.
    if [[ "$stateless_exit" != "$daemon_exit" ]]; then
        fail "$name" "exit code diverges (persisted): stateless=$stateless_exit daemon=$daemon_exit"
    else
        fail "$name" "stdout diverges (persisted)"
        diff <(echo "$stateless_out") <(echo "$daemon_out") | head -20 | sed 's/^/      /'
    fi
    return 1
}

# Both ways can agree on a failure as well, or on the page of another window. What they agree on has to be a success
# with this text in it (#582).
#   $1 - test name, $2 - the text, $3... - command args
agree_on() {
    local name="$1" text="$2"; shift 2
    compare_parity "$name" "$@" || return 1
    if [[ "$SAME_EXIT" -eq 0 && "$SAME_OUT" == *"$text"* ]]; then
        pass "$name is about the page of the test"
    else
        fail "$name" "both agree, but not on the page of the test: exit=$SAME_EXIT ${SAME_OUT:0:200} $(head -c 200 "$STATELESS_ERR")"
    fi
}

# Both ways agree on an empty title as well, while the page is still loading.
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [[ "$("$SB" get title $WIN 2>/dev/null)" == *"Safari Browser Test Page"* ]] && break
    sleep 0.5
done

# 1. documents
agree_on "documents" "$MARK" documents

# 2. get url (the current tab of the window)
agree_on "get url (its window)" "$MARK" get url $WIN

# 3. get title (the current tab of the window)
agree_on "get title (its window)" "Safari Browser Test Page" get title $WIN

# 3b. Without a target: the same refusal when several windows are open, the same page otherwise (#287).
# Both ways agree as well on the page of another window, when the one of the test has closed, or on another error. So what
# they agree on has to be the page of the test or that refusal (#582).
if compare_parity "get url (no target)" get url; then
    if [[ "$SAME_EXIT" -eq 0 && "$SAME_OUT" == *"$MARK"* ]]; then
        pass "get url (no target) is about the page of the test"
    elif [[ "$SAME_EXIT" -ne 0 ]] && grep -q "does not say which one it is for" "$STATELESS_ERR" \
         && grep -q "does not say which one it is for" "$DAEMON_ERR"; then
        pass "get url (no target) is refused, for several windows are open"
    else
        fail "get url (no target)" "neither the page of the test nor the refusal: exit=$SAME_EXIT ${SAME_OUT:0:200} / $(head -c 200 "$STATELESS_ERR") / $(head -c 200 "$DAEMON_ERR")"
    fi
fi

# 4. --url hit — the run nonce matches exactly tab A right now (tab B isn't
# open yet), so it's an unambiguous single-tab hit regardless of any leftover
# test-page tabs from other runs.
agree_on "get url --url <nonce> (unique)" "$MARK" get url --url "$MARK"

# 5. Ambiguous --url — add tab B (a distinct nonced URL → a genuine second tab,
# never a focus-existing no-op) so `--url <nonce>` now matches BOTH tabs. Both
# modes must exit non-zero with ambiguousWindowMatch.
"$SB" open --foreground --new-tab $WIN "$URL_B" > /dev/null 2>&1

# Wait until BOTH nonced tabs are actually registered before probing. Under
# load the new tab can take a moment to appear; probing too early would see
# one tab and (correctly) NOT report ambiguity — a false negative. Poll the
# precondition deterministically instead of a fixed sleep.
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [[ "$("$SB" documents 2>/dev/null | grep -cF -- "$MARK")" -ge 2 ]] && break
    sleep 0.5
done

# Retry the probe (same rationale as compare_parity): both modes must agree on
# a non-zero exit with a multi-match stderr. A real divergence persists; a
# transient (tab still settling) resolves on retry.
amb_ok=""
amb_fallback=""
for attempt in 1 2 3 4 5; do
    ambiguous_stateless_err=$(SAFARI_BROWSER_NAME="no-such-$$" "$SB" get url --url "$MARK" 2>&1 >/dev/null)
    ambiguous_stateless_exit=$?
    ambiguous_daemon_err=$(SAFARI_BROWSER_DAEMON=1 SAFARI_BROWSER_NAME="$NAME" "$SB" get url --url "$MARK" 2>&1 >/dev/null)
    ambiguous_daemon_exit=$?
    # #304: a fallback produces the same ambiguous error without the daemon.
    if [[ "$ambiguous_daemon_err" == *"[daemon fallback"* ]]; then
        amb_fallback=1
        break
    fi
    if [[ "$ambiguous_stateless_exit" != "0" && "$ambiguous_daemon_exit" != "0" \
          && "$ambiguous_stateless_exit" == "$ambiguous_daemon_exit" ]] \
       && echo "$ambiguous_stateless_err" | grep -qiE "ambiguous|multiple.*match" \
       && echo "$ambiguous_daemon_err"    | grep -qiE "ambiguous|multiple.*match"; then
        amb_ok=1
        break
    fi
    sleep 0.4
done

if [[ -n "$amb_fallback" ]]; then
    fail "ambiguousWindowMatch" "the daemon side did not use the daemon: $(grep -m1 '\[daemon fallback' <<<"$ambiguous_daemon_err")"
elif [[ -n "$amb_ok" ]]; then
    pass "ambiguousWindowMatch  (both modes fail-closed with multi-match stderr)"
else
    fail "ambiguousWindowMatch" "stateless_exit=$ambiguous_stateless_exit daemon_exit=$ambiguous_daemon_exit (after retries)"
    echo "      stateless stderr: ${ambiguous_stateless_err:0:200}"
    echo "      daemon stderr: ${ambiguous_daemon_err:0:200}"
fi

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
rm -f /tmp/parity-daemon-start
if [[ "$FAIL" -gt 0 ]]; then
    exit 1
fi
