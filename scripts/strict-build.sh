#!/bin/bash
# Build Sources and the tests with warnings as errors, and list every warning when it fails (#438).
#
# The strict build stops at the first module that has a warning, so the warnings of the
# modules that depend on it (the tests) stay unseen. When it fails, the package is built
# again from nothing without the flag, which compiles everything, and that build's warnings
# are listed. Both builds have a folder of their own: the flag is part of every compile
# command, so sharing .build would rebuild everything each time the two alternate.
set -u

cd "$(dirname "$0")/.." || exit 2
STRICT=.build/strict
LISTING=.build/strict-listing

# swift build writes colours and hyperlinks into its output even when it is not a terminal.
plain() { perl -pe 's/\e\[[0-9;]*m//g; s/\e\]8;;.*?(\e\\|\a)//g'; }

echo "→ swift build --build-tests -Xswiftc -warnings-as-errors"
OUTPUT="$(swift build --build-tests --scratch-path "$STRICT" -Xswiftc -warnings-as-errors 2>&1)" && {
  echo "strict-build: no warnings"
  exit 0
}

echo "strict-build: the strict build failed; building again without the flag to list every warning" >&2
rm -rf "$LISTING"
OUTPUT="$(printf '%s\n' "$OUTPUT" | plain)"
LISTED="$(swift build --build-tests --scratch-path "$LISTING" 2>&1)"
LISTED_STATUS=$?
LISTED="$(printf '%s\n' "$LISTED" | plain)"
WARNINGS="$(printf '%s\n' "$LISTED" | grep -E '^[^ ].*:[0-9]+:[0-9]+: warning: ' | sort -u)"
if [ "$LISTED_STATUS" -ne 0 ] || [ -z "$WARNINGS" ]; then
  # not a matter of warnings: the code does not compile, or the build could not run
  printf '%s\n' "$OUTPUT" >&2
  echo "strict-build: failed, and the build without the flag does not explain it by warnings (its exit status was $LISTED_STATUS); see the output above" >&2
  exit 1
fi
printf '%s\n' "$WARNINGS" >&2
echo "strict-build: $(printf '%s\n' "$WARNINGS" | wc -l | tr -d ' ') warning(s) with $(swift --version 2>/dev/null | head -1)" >&2
echo "  A newer toolchain can bring new warnings; they are fixed like any other." >&2
exit 1
