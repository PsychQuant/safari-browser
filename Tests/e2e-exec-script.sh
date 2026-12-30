#!/bin/bash
# e2e-exec-script.sh — Task 12.1 integration test for `safari-browser exec`
#
# Runs a multi-step JSON script against live Safari. Validates:
#   1. Variable capture: step 1 binds `$url`, step 2 references it via `$url`
#   2. Conditional skip: step uses `if:` against a captured variable
#   3. Result array shape: status/value/var/reason fields per spec
#
# Auto-skips with exit 77 when Safari isn't running or binary not installed.

set -u

# Binary under test: override with SAFARI_BROWSER_BIN=.build/debug/safari-browser
# to exercise current source (the default ~/bin build can be weeks-stale).
SB="${SAFARI_BROWSER_BIN:-$HOME/bin/safari-browser}"
export SAFARI_BROWSER_PROFILE= # the window of the test is in whichever profile Safari picks (#554)
FIXTURE="file://$(cd "$(dirname "$0")" && pwd)/Fixtures/test-page.html"

if ! pgrep -x Safari > /dev/null; then
    echo "  SKIP: Safari is not running."
    exit 77
fi
if [[ ! -x "$SB" ]]; then
    echo "  SKIP: $SB not installed. Run 'make install' first."
    exit 77
fi

# Open fixture once for the script to target.
"$SB" open "$FIXTURE" --new-window --allow-unscoped-window --foreground > /dev/null 2>&1
sleep 1

cleanup() {
    "$SB" close --url-endswith "test-page.html" --first-match 2>/dev/null || true
}
trap cleanup EXIT

# 4-step script:
#   0. get url → bind to $u
#   1. get title → bind to $t
#   2. js with substituted args → no var
#   3. js skipped because if:false
#
# `<<'JSON'` (quoted delimiter) does NO shell expansion, so `$u` / `$t` and
# every quote stay literal — `exec` itself performs the variable substitution.
# In step 2 `$u` and `$t` are string literals of JavaScript (#286). The previous single-quoted
# form broke out of the shell quote at `["'$u`, leaving an unbalanced `"` that
# made the whole script unparseable (`bash -n` failed since commit 3a99702).
SCRIPT=$(cat <<'JSON'
[
  {"cmd": "get url", "var": "u"},
  {"cmd": "get title", "var": "t"},
  {"cmd": "js", "args": ["return $u + ' :: ' + $t"]},
  {"cmd": "js", "args": ["1"], "if": "$u contains \"this-substring-is-absent\""}
]
JSON
)

OUT=$(echo "$SCRIPT" | "$SB" exec --url test-page 2>&1)
EXIT=$?

if [[ "$EXIT" -ne 0 ]]; then
    echo "  FAIL: exec exited $EXIT"
    echo "  --- stderr/stdout ---"
    echo "$OUT" | sed 's/^/    /'
    exit 1
fi

PASS=0
FAIL=0
check() {
    if echo "$OUT" | grep -q "$1"; then
        PASS=$((PASS + 1))
        echo "  ✓ $2"
    else
        FAIL=$((FAIL + 1))
        echo "  ✗ $2"
        echo "    expected to find: $1"
    fi
}

check '"step" : 0' "step 0 present in result array"
check '"var" : "u"' "step 0 captured as \$u"
check '"step" : 1' "step 1 present"
check '"var" : "t"' "step 1 captured as \$t"
check '"step" : 2' "step 2 present"
check '"value" : ".* :: ' "step 2 joined the two captured values"
check '"step" : 3' "step 3 present"
check '"status" : "skipped"' "step 3 skipped via if:false"
check '"reason" : "if:false"' "skip reason recorded"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -gt 0 ]] && exit 1
exit 0
