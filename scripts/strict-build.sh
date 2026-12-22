#!/bin/bash
# Build Sources and the tests with warnings as errors, and list every warning when it fails (#438).
#
# The strict build stops at the first module that has a warning, so the warnings of the
# modules that depend on it (the tests) stay unseen. When it fails, the package is built
# again from nothing without the flag, which compiles as much as it can. The strict build's
# output and the warnings and errors of the second build are both printed: which of them
# explains the failure is left to the reader. The builds have folders of their own: the flag
# is part of every compile command, so sharing .build would rebuild everything each time the
# two alternate.
set -u
unset CDPATH

cd "$(dirname "$0")/.." || exit 2
STRICT=.build/strict

# swift build writes colours and hyperlinks into its output even when it is not a terminal.
plain() { perl -pe 's/\e\[[0-9;]*m//g; s/\e\]8;;.*?(\e\\|\a)//g'; }
# one line for each; the lines that quote the source start with a space or a bar
diagnostics() { grep -E "^([^ |].*: )?($1): " | sort -u; }

echo "→ swift build --build-tests -Xswiftc -warnings-as-errors"
OUTPUT="$(swift build --build-tests --scratch-path "$STRICT" -Xswiftc -warnings-as-errors 2>&1)"
STATUS=$?
OUTPUT="$(printf '%s\n' "$OUTPUT" | plain)"
if [ "$STATUS" = 0 ]; then
  echo "strict-build: no warnings"
  exit 0
fi

printf '%s\n' "$OUTPUT" >&2
echo "strict-build: failed (exit status $STATUS) with $(swift --version 2>/dev/null | head -1)" >&2
echo "strict-build: building again without the flag, to list every warning" >&2
mkdir -p .build
LISTING="$(mktemp -d .build/strict-listing.XXXXXX)" || exit 1
trap 'rm -rf "$LISTING"' EXIT
LISTED="$(swift build --build-tests --scratch-path "$LISTING" 2>&1)"
LISTED_STATUS=$?
LISTED="$(printf '%s\n' "$LISTED" | plain)"
WARNINGS="$(printf '%s\n' "$LISTED" | diagnostics warning)"
ERRORS="$(printf '%s\n' "$LISTED" | diagnostics error)"
[ -z "$WARNINGS" ] || printf '%s\n' "$WARNINGS" >&2
[ -z "$ERRORS" ] || printf '%s\n' "$ERRORS" >&2
echo "strict-build: $(printf '%s' "$WARNINGS" | grep -c '') warning(s) in that build (exit status $LISTED_STATUS)" >&2
[ "$LISTED_STATUS" = 0 ] || echo "  It failed too, so warnings can be missing from the list." >&2
echo "  A newer toolchain can bring new warnings; they are fixed like any other." >&2
exit 1
