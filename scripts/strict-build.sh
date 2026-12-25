#!/bin/bash
# Build Sources and the tests with warnings as errors, and list every warning when it fails (#438).
#
# The strict build stops at the first module that has a warning, so the warnings of the
# modules that depend on it (the tests) stay unseen. When it fails, the package is built
# again from nothing without the flag. That build stops early only at an error. The strict build's
# output is printed, and then the warnings of the second build; when that one fails too, its
# whole output is printed first. Which of them explains the failure is left to the reader. The builds have folders of their own: the flag
# is part of every compile command, so sharing .build would rebuild everything each time the
# two alternate.
set -u -o pipefail
set +e # a caller can hand down errexit in SHELLOPTS, and a failed build is what this script reports
unset CDPATH
command -v perl > /dev/null || { echo "strict-build: needs perl to read the output of swift build" >&2; exit 2; }

cd "$(dirname "$0")/.." || exit 2
STRICT=.build/strict
LISTING=
# One run at a time in a checkout: they share the folder. The lock is on the folder of the checkout: git replaces this
# file when it changes, and `make clean` deletes .build. It ends with the process, however it ends; the builds do not
# inherit it (9<&- below).
exec 9< . || exit 2
perl -e 'use Fcntl ":flock"; open(my $f, "<&=", 9) or exit 1; exit 0 if flock($f, LOCK_EX | LOCK_NB);
  print STDERR "strict-build: waiting for another run in this checkout\n"; flock($f, LOCK_EX) or exit 1' \
  || { echo "strict-build: could not take the lock" >&2; exit 2; }
# A build that finds everything done does not say its warnings again, and would pass: what a build leaves is kept
# only when it had none. For the same reason the manifest is read anew each time; what Package.swift warns of is
# otherwise said once, and never again on this machine. A run that was killed could not remove the folder, so
# one that no run has marked as clean is removed first.
CLEAN="$STRICT/no-warnings"
if [ -e "$CLEAN" ]; then rm -f "$CLEAN"; else rm -rf "$STRICT"; fi
rm -rf .build/strict-listing.* # of a killed run too; nobody else is here
trap 'rm -rf "$STRICT" ${LISTING:+"$LISTING"}' EXIT
build() { local folder="$1"; shift; swift build --build-tests --manifest-cache none --scratch-path "$folder" "$@" 2>&1 9<&-; }

# swift build writes colours and hyperlinks into its output even when it is not a terminal.
plain() { perl -pe 's/\e\[[0-9;]*m//g; s/\e\]8;;.*?(\e\\|\a)//g'; }
# What stands first in a line, or after what it begins with, says what the line is: a place in the code, or
# names ("/x/Package.swift: LibTests-product: ld: "). So an error or a note that speaks of a "warning: " is
# none. The indented lines after a warning belong to it (SwiftPM names files there), and so does the line that says
# where the macro is used that the warning is in. The first that quotes the source, which begins with a line number
# and a bar, ends the warning, whatever it says: the frame around the code of a macro has no number. The same warning is
# listed once.
warnings() {
  perl -ne 'sub out { print $w if $w ne "" && !$seen{$w}++; $w = "" }
    next if /^\s*$/;
    if (/^`- /) { $w .= $_ if $w ne ""; next }
    if (/^\s*\d*\s*\|/) { out(); next }
    if (/^\s/) { $w .= $_ if $w ne ""; next }
    out(); $w = $_ if /^(?:(?!(?:warning|error|note): )(?:.*?:\d+(?::\d+)?: |(?:(?!(?:warning|error|note): )(?:\/[^:]*|[^\s:]+): )+))?(warning|error): / && $1 eq "warning";
    END { out() }'
}

unread() { echo "strict-build: the output of swift build could not be read (perl failed)" >&2; exit 2; }

echo "→ swift build --build-tests -Xswiftc -warnings-as-errors"
OUTPUT="$(build "$STRICT" -Xswiftc -warnings-as-errors)"
STATUS=$?
OUTPUT="$(printf '%s\n' "$OUTPUT" | plain)" || unread
if [ "$STATUS" = 0 ]; then
  # A warning of the package manager itself is not the compiler's to turn into an error, and whether it
  # fails the build is up to the toolchain.
  WARNINGS="$(printf '%s\n' "$OUTPUT" | warnings)" || unread
  [ -n "$WARNINGS" ] || { : > "$CLEAN" && trap - EXIT; echo "strict-build: no warnings"; exit 0; }
  printf '%s\n' "$WARNINGS" >&2
  echo "strict-build: the build passed with these warnings, with $(swift --version 2>/dev/null | head -1)" >&2
  exit 1
fi

printf '%s\n' "$OUTPUT" >&2
echo "strict-build: failed (exit status $STATUS) with $(swift --version 2>/dev/null | head -1)" >&2
echo "strict-build: building again without the flag, to list every warning" >&2
mkdir -p .build
LISTING="$(mktemp -d .build/strict-listing.XXXXXX)" || exit 1
LISTED="$(build "$LISTING")"
LISTED_STATUS=$?
LISTED="$(printf '%s\n' "$LISTED" | plain)" || unread
WARNINGS="$(printf '%s\n' "$LISTED" | warnings)" || unread
if [ "$LISTED_STATUS" != 0 ]; then
  printf '%s\n' "$LISTED" >&2
  echo "strict-build: that was the second build, which failed too; its warnings are:" >&2
fi
[ -z "$WARNINGS" ] || printf '%s\n' "$WARNINGS" >&2
# The lines that belong to a warning are indented, or begin with "`- " (where the macro is used).
echo "strict-build: $(printf '%s' "$WARNINGS" | grep -v '^`- ' | grep -c '^[^[:space:]]') warning(s) in that build (exit status $LISTED_STATUS)" >&2
[ "$LISTED_STATUS" = 0 ] || echo "  It failed and stopped early: warnings of any file it had not compiled by then are missing from the list, in the same module too." >&2
echo "  A newer toolchain can bring new warnings; they are fixed like any other." >&2
exit 1
