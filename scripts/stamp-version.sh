#!/bin/bash
# Stamp the build version into the tracked placeholder, run a command, restore the
# placeholder. (#278, change add-cli-version)
#
#   scripts/stamp-version.sh <version-file> -- <command> [args...]
#
# Run from the repository root. The version is `git describe --tags --match
# 'v[0-9]*' --always --dirty`:
#
#   - It is computed BEFORE the file is touched. Writing the stamp first would make
#     every stamped build report `-dirty`, because the stamp itself is a tracked
#     modification.
#   - `--match 'v[0-9]*'` keeps IDD baseline tags (`idd-217-baseline`) out of the
#     string; without it `main` describes itself as `idd-217-baseline-31-g...`.
#   - Anything that is not letters, digits, `.`, `_`, `+` or `-`, or any git failure
#     (no .git, no git, no commits), becomes `unknown`. The value ends up inside a
#     Swift string literal, so a quote in a tag name must not reach the file.
#
# The original file is restored from a backup copy rather than `git checkout`, so a
# source archive without .git restores too. It is restored on every way out: the
# command succeeding, failing, or the wrapper receiving INT/QUIT/TERM/HUP. The command
# runs as a child we wait on, because bash defers a trap until a foreground child
# exits, and a TERM during a 30 s release build should not wait 30 s to clean up.
#
# Two runs in one tree, and a run that was killed (#281):
#   - Runs in the same tree take turns: a lock (flock) on .build/stamp-version.lockfile under
#     the current directory is held from before the tree is described until the original
#     is back. Without it a second run described the tree while the first one's stamp was
#     in it (`-dirty`), backed that stamp up as the original and put it back at the end.
#     The system releases the lock when its owner ends, also when it was killed with SIGKILL,
#     which no trap sees. So nobody has to find out that an owner is dead and remove its lock:
#     with a lock directory two runs could do that at once, and both stamped. The file holds
#     the owner's pid, for the message only, and stays.
#     The lock ends only when nobody has its descriptor any more. So what can go on running after
#     this script does not get it: the command, and git, which with core.fsmonitor leaves a daemon. The
#     shell of each `$(…)` with git closes it first; `git … 9>&-` in there would leave it to that shell.
#   - A stamp found in the file while holding the lock was left by such a killed run: no
#     other run can be stamping. It is reset to the placeholder before the tree is described,
#     so it neither makes this run `-dirty` nor gets backed up as the original.
#   - Only the value on the `static let value = "..."` line is replaced, so the rest of the
#     file (its comments) stays, and resetting a leftover stamp gives back the tracked file.
#     A value other than `unknown` is taken to be a stamp; the tracked placeholder is `unknown`.
set -u

usage() {
  echo "usage: $0 <version-file> -- <command> [args...]" >&2
  exit 2
}

[ $# -ge 3 ] && [ "$2" = "--" ] || usage
FILE="$1"
shift 2
[ -f "$FILE" ] || { echo "stamp-version: $FILE does not exist" >&2; exit 2; }

# The value on the first `static let value = "..."` line of a file; empty when there is none.
value_of() { sed -n 's/.*static let value = "\([^"]*\)".*/\1/p' "$1" | head -1; }
# Writes $1 as the value of $2, keeping every other line. $1 is `unknown` or a version that
# passed the whitelist below, so it holds no character that sed would read in a replacement.
set_value() {
  local done=1
  WORK="$(mktemp "${TMPDIR:-/tmp}/stamp-version.XXXXXX")" || return 1
  sed "s/\(static let value = \"\)[^\"]*\"/\1$1\"/" "$2" > "$WORK" && cp "$WORK" "$2" && done=0
  rm -f "$WORK"; WORK=""
  return "$done"
}

LOCK=".build/stamp-version.lockfile"
# Descriptor 9 has the lock. Bash cannot take one itself; one that perl takes on an inherited descriptor belongs to the
# open file and stays when perl ends. (`lockf` on a descriptor is not in every macOS.) With the lock, the pid of this
# script takes the place of what the file held. Status 75: another run has it. Any other: no lock can be
# taken; 1 is what perl also ends with for reasons of its own, so it does not mean "wait".
# `binmode`: an environment can give every file of perl a UTF-8 layer, and `syswrite` ends perl on such a file.
try_lock() {
  perl -MFcntl=:flock -MErrno=EWOULDBLOCK -e 'open(my $f, ">&=", 9) or exit 2; binmode($f);
    flock($f, LOCK_EX | LOCK_NB) or exit($! == EWOULDBLOCK ? 75 : 3);
    truncate($f, 0); syswrite($f, getppid() . "\n");'
}
release_lock() { exec 9>&-; }

# --- take turns with other runs in this tree ------------------------------------------
# The traps are set first, so that a signal while waiting, or while the lock is held,
# releases the lock.
BACKUP=""
WORK=""   # a temporary file of the moment; a signal can come before the line that removes it
CHILD=""
restore() {
  [ -n "$WORK" ] && rm -f "$WORK"
  WORK=""
  if [ -n "$BACKUP" ] && [ -f "$BACKUP" ]; then
    # Keep the backup when the copy back fails: it is the only copy of the original.
    if cp "$BACKUP" "$FILE"; then
      rm -f "$BACKUP"
    else
      echo "stamp-version: could not restore $FILE; the original is kept at $BACKUP" >&2
    fi
  fi
  BACKUP=""
}
on_signal() { # exit status 128+n, the shell convention
  [ -n "$CHILD" ] && kill "$CHILD" 2>/dev/null
  restore
  release_lock
  exit "$1"
}
trap 'restore; release_lock' EXIT
trap 'on_signal 130' INT
trap 'on_signal 143' TERM
trap 'on_signal 129' HUP
trap 'on_signal 131' QUIT

mkdir -p "$(dirname "$LOCK")" 2>/dev/null
{ exec 9>>"$LOCK"; } 2>/dev/null || { echo "stamp-version: cannot open the lock $LOCK" >&2; exit 2; }
SAID_WAITING=""
while :; do
  try_lock; TAKEN=$?
  [ "$TAKEN" -eq 0 ] && break
  [ "$TAKEN" -eq 75 ] || { echo "stamp-version: cannot lock $LOCK (perl ended with $TAKEN)" >&2; exit 2; }
  HOLDER="$(cat "$LOCK" 2>/dev/null)"
  if [ -z "$SAID_WAITING" ] && [ -n "$HOLDER" ]; then
    echo "stamp-version: waiting for another stamp-version run in this tree (pid $HOLDER) to finish" >&2
    SAID_WAITING=1
  fi
  sleep 0.2
done

# Holding the lock, a stamp in the file can only have been left by a killed run.
LEFT="$(value_of "$FILE")"
if [ -n "$LEFT" ] && [ "$LEFT" != "unknown" ]; then
  echo "stamp-version: $FILE holds the stamp \"$LEFT\" left behind by an interrupted run; putting the placeholder back first" >&2
  set_value unknown "$FILE" || { echo "stamp-version: could not reset $FILE" >&2; exit 2; }
fi

# The tree must be the root of its own repository. `git describe` walks up the parent
# directories, so a source archive unpacked inside some other repository would
# otherwise be stamped with that repository's tag, a value that looks real.
VERSION="unknown"
TOP="$(exec 9>&-; git rev-parse --show-toplevel 2>/dev/null)" && TOP="$(cd "$TOP" 2>/dev/null && pwd -P)"
HERE="$(pwd -P)"
if [ -n "${TOP:-}" ] && [ "$TOP" = "$HERE" ] \
   && DESCRIBED="$(exec 9>&-; git describe --tags --match 'v[0-9]*' --always --dirty 2>/dev/null)" && [ -n "$DESCRIBED" ]; then
  # LC_ALL=C: bracket ranges follow the locale's collation order in bash 3.2, and
  # under en_US.UTF-8 a range like A-Z lets non-ASCII letters through.
  case "$(LC_ALL=C; printf '%s' "$DESCRIBED" | LC_ALL=C tr -d 'A-Za-z0-9._+-')" in
    "") VERSION="$DESCRIBED" ;;       # nothing outside the whitelist
    *) ;;                             # unsafe for a Swift literal: keep "unknown"
  esac
fi

WORK="$(mktemp "${TMPDIR:-/tmp}/stamp-version.XXXXXX")" || exit 2
cp "$FILE" "$WORK" || exit 2
BACKUP="$WORK" WORK=""

if grep -q 'static let value = "[^"]*"' "$FILE"; then
  set_value "$VERSION" "$FILE" || exit 2
else
  # no value line to replace: write the whole declaration, as before #281
  printf 'enum BuildVersion { static let value = "%s" }\n' "$VERSION" > "$FILE"
fi

# Not with the lock: what a killed run left running must not hold it.
"$@" <&0 9>&- &
CHILD=$!
wait "$CHILD"
CODE=$?
CHILD=""
exit "$CODE"
