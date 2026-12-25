#!/bin/bash
# Behavior tests for scripts/stamp-version.sh (#278, change add-cli-version).
#
# The stamping step wraps the release build, and a release build takes ~30 s, so
# these tests run the wrapper around cheap commands (cat, false, sleep) inside
# throwaway git repositories instead of building anything.
#
# Usage: /bin/bash scripts/stamp-version-test.sh   (the Makefile runs it under /bin/bash,
#                                                  the bash 3.2 that stamp-version.sh runs under)
set -u

SCRIPT="$(cd "$(dirname "$0")" && pwd)/stamp-version.sh"
FILE="Sources/SafariBrowser/BuildVersion.swift"
PLACEHOLDER='enum BuildVersion { static let value = "unknown" }'

PASS=0
FAIL=0
TMPROOT="$(mktemp -d)"
trap 'rm -rf "$TMPROOT"' EXIT
# Every case runs with a TMPDIR inside the suite's own temp root: a backup file the wrapper
# does not remove is then counted by the check at the end of this file, and cannot be left
# in the caller's real TMPDIR (#311).
export TMPDIR="$TMPROOT/tmp"
mkdir -p "$TMPDIR"

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; if [ -n "${2:-}" ]; then echo "       $2"; fi; }

assert_eq() { # name expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else fail "$1" "expected [$2] got [$3]"; fi
}
assert_match() { # name regex actual
  if printf '%s' "$3" | grep -Eq "$2"; then ok "$1"; else fail "$1" "expected /$2/ got [$3]"; fi
}

# A repo whose tracked placeholder is already committed, tagged v1.2.3 on HEAD.
new_repo() { # dir
  mkdir -p "$1/$(dirname "$FILE")"
  (
    cd "$1" || exit 1
    git init -q . && git config user.email t@example.com && git config user.name t
    printf '%s\n' "$PLACEHOLDER" > "$FILE"
    echo a > other.txt
    git add -A && git commit -q -m one && git tag v1.2.3
    echo .build/ >> .git/info/exclude   # the lock file stays there; the real tree ignores .build too
  )
}
# Runs a command and ends it after 20 seconds, so that a run that waits for a lock for ever is a failure and no hang.
ends_soon() {
  perl -e 'my $p = fork; if (!$p) { exec @ARGV; exit 127 } $SIG{ALRM} = sub { kill 9, $p }; alarm 20; waitpid $p, 0; exit($? & 127 ? 124 : $? >> 8)' "$@"
}
placeholder_back() { # dir
  [ "$(cat "$1/$FILE")" = "$PLACEHOLDER" ]
}

echo "stamp-version.sh"

if [ ! -x "$SCRIPT" ]; then
  fail "scripts/stamp-version.sh exists and is executable" "$SCRIPT"
  echo; echo "$PASS passed, $FAIL failed"; exit 1
fi

# 1. exactly on a release tag, clean tree -> the tag itself (stamping must not make the tree dirty)
R="$TMPROOT/exact"; new_repo "$R"
OUT="$(cd "$R" && "$SCRIPT" "$FILE" -- cat "$FILE")"
assert_eq "on a tag the stamped value is the tag" 'enum BuildVersion { static let value = "v1.2.3" }' "$OUT"
placeholder_back "$R" && ok "placeholder restored after success" || fail "placeholder restored after success"

# 2. commits after the tag -> describe form
R="$TMPROOT/after"; new_repo "$R"
(cd "$R" && echo b > other.txt && git commit -q -am two)
OUT="$(cd "$R" && "$SCRIPT" "$FILE" -- cat "$FILE")"
assert_match "after a tag the stamped value is tag-count-gsha" '"v1\.2\.3-1-g[0-9a-f]+"' "$OUT"

# 3. an idd-* baseline tag nearer to HEAD must not win
R="$TMPROOT/baseline"; new_repo "$R"
(cd "$R" && echo b > other.txt && git commit -q -am two && git tag idd-217-baseline)
OUT="$(cd "$R" && "$SCRIPT" "$FILE" -- cat "$FILE")"
assert_match "idd-* tags are ignored" '"v1\.2\.3-1-g[0-9a-f]+"' "$OUT"
case "$OUT" in *idd-*) fail "no idd- text in the stamped value" "$OUT" ;; *) ok "no idd- text in the stamped value" ;; esac

# 4. uncommitted change to a tracked file -> -dirty
R="$TMPROOT/dirty"; new_repo "$R"
(cd "$R" && echo changed > other.txt)
OUT="$(cd "$R" && "$SCRIPT" "$FILE" -- cat "$FILE")"
assert_match "a tracked modification adds -dirty" '"v1\.2\.3-dirty"' "$OUT"

# 5. failing command: its exit status is returned and the placeholder is restored
R="$TMPROOT/fail"; new_repo "$R"
(cd "$R" && "$SCRIPT" "$FILE" -- false); CODE=$?
assert_eq "a failing command's exit status is returned" "1" "$CODE"
placeholder_back "$R" && ok "placeholder restored after failure" || fail "placeholder restored after failure"

R="$TMPROOT/code7"; new_repo "$R"
(cd "$R" && "$SCRIPT" "$FILE" -- sh -c 'exit 7'); CODE=$?
assert_eq "exit status 7 is passed through unchanged" "7" "$CODE"

# 6. TERM while the command runs: the placeholder comes back without waiting for the command
# `exec`, so that $! is the wrapper: bash 5 execs the last command of a ( ... ) & list by
# itself, bash 3.2 does not, and TERM then stopped only the subshell while the wrapper
# lived on for its 30 s (#311).
R="$TMPROOT/term"; new_repo "$R"
( cd "$R" && mkdir -p tmp && TMPDIR="$R/tmp" exec "$SCRIPT" "$FILE" -- sleep 30 ) &
PID=$!
N=0; while [ $N -lt 400 ] && placeholder_back "$R"; do sleep 0.1; N=$((N + 1)); done
if placeholder_back "$R"; then
  fail "stamp is visible while the command runs" "file never changed"
else
  ok "stamp is visible while the command runs"
fi
kill -TERM "$PID" 2>/dev/null
N=0; while [ $N -lt 50 ] && kill -0 "$PID" 2>/dev/null; do sleep 0.1; N=$((N + 1)); done
if kill -0 "$PID" 2>/dev/null; then
  kill -KILL "$PID" 2>/dev/null; fail "TERM ends the wrapper within 5 s"
else
  ok "TERM ends the wrapper within 5 s"
fi
wait "$PID" 2>/dev/null; CODE=$?
assert_eq "the wrapper exits 143 after TERM" "143" "$CODE"
placeholder_back "$R" && ok "placeholder restored after TERM" || fail "placeholder restored after TERM"
LEFT="$(ls "$R/tmp" 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "no backup file leaked after TERM" "0" "$LEFT"
pkill -P "$PID" 2>/dev/null || true   # only this test's own child, never other users of `sleep 30`

# 7. no .git directory -> unknown, and the command still runs
R="$TMPROOT/nogit"; mkdir -p "$R/$(dirname "$FILE")"; printf '%s\n' "$PLACEHOLDER" > "$R/$FILE"
OUT="$(cd "$R" && "$SCRIPT" "$FILE" -- cat "$FILE")"; CODE=$?
assert_eq "without .git the stamped value is unknown" "$PLACEHOLDER" "$OUT"
assert_eq "without .git the command still succeeds" "0" "$CODE"

# 8. a version that would break the Swift literal is replaced by unknown
R="$TMPROOT/quote"; new_repo "$R"
(cd "$R" && git tag -d v1.2.3 >/dev/null && git tag 'v1.0"x')
OUT="$(cd "$R" && "$SCRIPT" "$FILE" -- cat "$FILE")"
assert_eq "a double quote in the version is replaced by unknown" "$PLACEHOLDER" "$OUT"

# 9. INT and QUIT behave like TERM: placeholder restored, wrapper ends, backup not leaked
for SIG in INT QUIT; do
  R="$TMPROOT/sig$SIG"; new_repo "$R"
  # A job started with & in a non-interactive shell inherits "ignore INT/QUIT", and bash cannot
  # trap a signal that was ignored on entry. A terminal's Ctrl-C does not have that problem, so
  # reset both to their default before exec to model it.
  ( cd "$R" && mkdir -p tmp && TMPDIR="$R/tmp" exec python3 -c 'import os,signal,sys
signal.signal(signal.SIGINT,signal.SIG_DFL); signal.signal(signal.SIGQUIT,signal.SIG_DFL)
os.execv(sys.argv[1],sys.argv[1:])' "$SCRIPT" "$FILE" -- sleep 30 ) &
  PID=$!
  N=0; while [ $N -lt 400 ] && placeholder_back "$R"; do sleep 0.1; N=$((N + 1)); done
  kill -"$SIG" "$PID" 2>/dev/null
  N=0; while [ $N -lt 50 ] && kill -0 "$PID" 2>/dev/null; do sleep 0.1; N=$((N + 1)); done
  if kill -0 "$PID" 2>/dev/null; then kill -KILL "$PID" 2>/dev/null; fail "$SIG ends the wrapper within 5 s"; else ok "$SIG ends the wrapper within 5 s"; fi
  wait "$PID" 2>/dev/null
  placeholder_back "$R" && ok "placeholder restored after $SIG" || fail "placeholder restored after $SIG"
  LEFT="$(ls "$R/tmp" 2>/dev/null | wc -l | tr -d ' ')"
  assert_eq "no backup file leaked after $SIG" "0" "$LEFT"
  pkill -P "$PID" 2>/dev/null || true
done

# spectra-scenario: build-and-install / The working tree is left unchanged by an interrupted build
# A signal can come when the stamp has just been written and its temporary file is still there.
R="$TMPROOT/midwrite"; new_repo "$R"; mkdir -p "$R/tmp" "$TMPROOT/slowcp"
printf '#!/bin/bash\n/bin/cp "$@"; CODE=$?\ncase "$2" in Sources/*) touch "%s"; sleep 1;; esac\nexit $CODE\n' "$TMPROOT/written" > "$TMPROOT/slowcp/cp"
chmod 755 "$TMPROOT/slowcp/cp"
( cd "$R" && PATH="$TMPROOT/slowcp:$PATH" TMPDIR="$R/tmp" exec "$SCRIPT" "$FILE" -- true ) &
PID=$!
N=0; while [ $N -lt 400 ] && [ ! -f "$TMPROOT/written" ]; do sleep 0.05; N=$((N + 1)); done
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null
assert_eq "TERM while the stamp is being written exits 143" "143" "$?"
placeholder_back "$R" && ok "and the placeholder is back" || fail "and the placeholder is back"
assert_eq "and no temporary file is left" "0" "$(ls "$R/tmp" | wc -l | tr -d ' ')"

# It can also come when the backup is there and still empty. An empty backup must not be copied over the file.
R="$TMPROOT/midbackup"; new_repo "$R"; mkdir -p "$R/tmp" "$TMPROOT/slowmktemp"
printf '#!/bin/bash\n%s "$@"; CODE=$?\ntouch "%s"; sleep 1\nexit $CODE\n' "$(command -v mktemp)" "$TMPROOT/made" > "$TMPROOT/slowmktemp/mktemp"
chmod 755 "$TMPROOT/slowmktemp/mktemp"
( cd "$R" && PATH="$TMPROOT/slowmktemp:$PATH" TMPDIR="$R/tmp" exec "$SCRIPT" "$FILE" -- true ) &
PID=$!
N=0; while [ $N -lt 400 ] && [ ! -f "$TMPROOT/made" ]; do sleep 0.05; N=$((N + 1)); done
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null
assert_eq "TERM while the backup is being made exits 143" "143" "$?"
placeholder_back "$R" && ok "and the file is as it was" || fail "and the file is as it was" "$(cat "$R/$FILE")"
assert_eq "and no backup is left" "0" "$(ls "$R/tmp" | wc -l | tr -d ' ')"

# 10. a source archive unpacked inside ANOTHER repository must not borrow that repository's tag
R="$TMPROOT/outer"; new_repo "$R"
mkdir -p "$R/vendor/pkg/$(dirname "$FILE")"; printf '%s\n' "$PLACEHOLDER" > "$R/vendor/pkg/$FILE"
OUT="$(cd "$R/vendor/pkg" && "$SCRIPT" "$FILE" -- cat "$FILE")"
assert_eq "a nested tree without its own .git stamps unknown" "$PLACEHOLDER" "$OUT"

# 11. non-ASCII letters are rejected whatever the locale
R="$TMPROOT/locale"; new_repo "$R"
(cd "$R" && git tag -d v1.2.3 >/dev/null && git tag 'v1é')
OUT="$(cd "$R" && LC_ALL=en_US.UTF-8 "$SCRIPT" "$FILE" -- cat "$FILE")"
assert_eq "a non-ASCII letter in the version is replaced by unknown (en_US.UTF-8)" "$PLACEHOLDER" "$OUT"

# 12. if the original cannot be copied back, the backup is kept and says where
R="$TMPROOT/restorefail"; new_repo "$R"; mkdir -p "$R/tmp"
ERR="$(cd "$R" && TMPDIR="$R/tmp" "$SCRIPT" "$FILE" -- sh -c "chmod 444 '$FILE'; chmod 555 '$(dirname "$FILE")'" 2>&1 >/dev/null)"
chmod 755 "$R/$(dirname "$FILE")" 2>/dev/null; chmod 644 "$R/$FILE" 2>/dev/null
case "$ERR" in *"original is kept at"*) ok "restore failure names the kept backup" ;; *) fail "restore failure names the kept backup" "$ERR" ;; esac
[ "$(ls "$R/tmp" | wc -l | tr -d ' ')" = "1" ] && ok "the backup survives a failed restore" || fail "the backup survives a failed restore"

# spectra-scenario: build-and-install / Two builds at once in one tree take turns
# (started through the wrapper; case 17 checks that `make build` goes through it)
# 13. two runs at once in one tree (#281): the second waits until the first has put the
# placeholder back. Without that, the second described the tree while the first one's stamp
# was in it (so `-dirty`), backed that stamp up as the original and "restored" it at the end.
R="$TMPROOT/overlap"; new_repo "$R"; M="$TMPROOT/overlap-marks"; mkdir -p "$M"
(cd "$R" && "$SCRIPT" "$FILE" -- true)   # a run before them, whose pid the lock file has then
( cd "$R" && exec "$SCRIPT" "$FILE" -- sh -c "touch '$M/a-started'; while [ ! -f '$M/a-go' ]; do sleep 0.05; done" ) &
PID_A=$!
N=0; while [ $N -lt 100 ] && [ ! -f "$M/a-started" ]; do sleep 0.05; N=$((N + 1)); done
( cd "$R" && exec "$SCRIPT" "$FILE" -- sh -c "cat '$FILE' > '$M/b-saw'" ) 2>"$M/b-stderr" &
PID_B=$!
sleep 1
assert_eq "the lock file names the run that has the lock, and only that one" "$PID_A" "$(cat "$R/.build/stamp-version.lockfile")"
[ ! -f "$M/b-saw" ] && ok "a second run in the same tree waits for the first" || fail "a second run in the same tree waits for the first" "$(cat "$M/b-saw")"
case "$(cat "$M/b-stderr")" in *"waiting for"*"$PID_A"*) ok "the waiting run says what it waits for" ;; *) fail "the waiting run says what it waits for" "$(cat "$M/b-stderr")" ;; esac
touch "$M/a-go"
wait "$PID_A"; CODE_A=$?
N=0; while [ $N -lt 100 ] && kill -0 "$PID_B" 2>/dev/null; do sleep 0.05; N=$((N + 1)); done
if kill -0 "$PID_B" 2>/dev/null; then kill -KILL "$PID_B" 2>/dev/null; fail "the second run ends once the first has"; else ok "the second run ends once the first has"; fi
wait "$PID_B"; CODE_B=$?
assert_eq "both overlapping runs succeed" "0 0" "$CODE_A $CODE_B"
assert_eq "the second run stamps the clean version, not the first one's stamp as -dirty" 'enum BuildVersion { static let value = "v1.2.3" }' "$(cat "$M/b-saw" 2>/dev/null)"
placeholder_back "$R" && ok "placeholder restored after two overlapping runs" || fail "placeholder restored after two overlapping runs" "$(cat "$R/$FILE")"
assert_eq "the tree is clean after two overlapping runs" "" "$(cd "$R" && git status --porcelain)"
OUT="$(cd "$R" && ends_soon "$SCRIPT" "$FILE" -- true 2>&1)"; assert_eq "the lock is released" "0 " "$? $OUT"

# 14. a run killed with SIGKILL leaves its stamp behind (nothing can trap KILL).
# The next run in that tree must not keep the stamp alive (#281): the system has released the
# dead run's lock, so it puts the placeholder back before it describes the tree (so its own stamp is not
# -dirty), and the file ends as committed. The file has text around the value line here, as
# the real BuildVersion.swift does, and that text must survive both the stamp and the repair.
R="$TMPROOT/killed"; new_repo "$R"; mkdir -p "$R/tmp"
COMMENT='/// The build version (a comment the stamp keeps).'
printf '%s\n%s\n' "$COMMENT" "$PLACEHOLDER" > "$R/$FILE"
(cd "$R" && git commit -q -am comment && git tag -f v1.2.3 >/dev/null)
COMMITTED="$(cat "$R/$FILE")"
STAMPED="$(printf '%s\n%s' "$COMMENT" 'enum BuildVersion { static let value = "v1.2.3" }')"
( cd "$R" && TMPDIR="$R/tmp" exec "$SCRIPT" "$FILE" -- sh -c 'touch "$1"; exec sleep 60' _ "$TMPROOT/killed-started" ) &
PID=$!
# The stamp is there before the command is, so the command says itself that it runs.
N=0; while [ $N -lt 400 ] && [ ! -f "$TMPROOT/killed-started" ]; do sleep 0.05; N=$((N + 1)); done
CHILDREN="$(pgrep -P "$PID" 2>/dev/null)"
kill -KILL "$PID" 2>/dev/null; wait "$PID" 2>/dev/null
# Its command (the sleep) still runs, as a compiler would: it must not have the lock.
[ -n "$CHILDREN" ] && kill -0 $CHILDREN 2>/dev/null && ok "the command of the killed run is still there" || fail "the command of the killed run is still there"
assert_eq "the stamp changes only the value line" "$STAMPED" "$(cat "$R/$FILE")"
assert_eq "the lock file still names the killed run" "$PID" "$(cat "$R/.build/stamp-version.lockfile" 2>/dev/null)"
rm -f "$R"/tmp/stamp-version.*   # the killed run's backup: nothing can clean up after SIGKILL
OUT="$(cd "$R" && TMPDIR="$R/tmp" ends_soon "$SCRIPT" "$FILE" -- cat "$FILE" 2>"$TMPROOT/killed-stderr")"; CODE=$?
[ -n "$CHILDREN" ] && kill $CHILDREN 2>/dev/null
assert_eq "the run after a killed one succeeds" "0" "$CODE"
assert_eq "the run after a killed one stamps the clean version, not -dirty" "$STAMPED" "$OUT"
case "$(cat "$TMPROOT/killed-stderr")" in *"left behind"*) ok "it says it found a stamp left behind" ;; *) fail "it says it found a stamp left behind" "$(cat "$TMPROOT/killed-stderr")" ;; esac
assert_eq "the file is as committed after the run after a killed one" "$COMMITTED" "$(cat "$R/$FILE")"
assert_eq "the tree is clean after the run after a killed one" "" "$(cd "$R" && git status --porcelain)"
grep -q waiting "$TMPROOT/killed-stderr" && fail "nobody waits for the dead run" || ok "nobody waits for the dead run"
assert_eq "the run after a killed one leaves no backup" "0" "$(ls "$R/tmp" | wc -l | tr -d ' ')"

# 15. a stamp left behind without a lock (by a run from before the lock, or a lock removed by
# hand) is repaired the same way
R="$TMPROOT/leftover"; new_repo "$R"
printf 'enum BuildVersion { static let value = "v0.9.0-3-gabcdef1" }\n' > "$R/$FILE"
OUT="$(cd "$R" && "$SCRIPT" "$FILE" -- cat "$FILE" 2>/dev/null)"
assert_eq "a leftover stamp does not make the run -dirty" 'enum BuildVersion { static let value = "v1.2.3" }' "$OUT"
placeholder_back "$R" && ok "a leftover stamp is replaced by the placeholder" || fail "a leftover stamp is replaced by the placeholder" "$(cat "$R/$FILE")"

# 18. many runs that start at the same moment after one that was killed. Taking its lock over was two steps, and a
# second run could delete the lock that the first had just made: both stamped at once. A run that found the lock gone
# between two steps ended with "cannot create the lock".
# spectra-scenario: build-and-install / A stamp left by a killed build does not outlive the next build
R="$TMPROOT/race"; new_repo "$R"; M="$TMPROOT/race-marks"; mkdir -p "$M"
for ROUND in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  # what a killed run leaves: of this version, and of the one before it
  printf 'enum BuildVersion { static let value = "v0.9.0-3-gabcdef1" }\n' > "$R/$FILE"
  mkdir -p "$R/.build/stamp-version.lock"; echo 999999 > "$R/.build/stamp-version.lock/pid"; echo 999999 > "$R/.build/stamp-version.lockfile"
  PIDS=""
  for RUN in 1 2 3 4; do
    ( cd "$R" && exec "$SCRIPT" "$FILE" -- /bin/bash -c "mkdir '$M/inside' 2>/dev/null || echo both >> '$M/overlaps'; cat '$FILE' >> '$M/saw'; sleep 0.02; rmdir '$M/inside' 2>/dev/null" ) 2>>"$M/stderr" &
    PIDS="$PIDS $!"
  done
  for PID in $PIDS; do wait "$PID" || echo "$ROUND" >> "$M/failed"; done
done
assert_eq "one run of each round, the first, finds the stamp that was left" "15" "$(grep -c 'v0.9.0-3-gabcdef1.*left behind' "$M/stderr")"
assert_eq "no two runs are inside at once after a killed one" "0" "$(cat "$M/overlaps" 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "every one of them runs its command" "" "$(cat "$M/failed" 2>/dev/null; grep cannot "$M/stderr" | sort | uniq -c)"
assert_eq "every one of them sees the clean version" "60 enum BuildVersion { static let value = \"v1.2.3\" }" "$(sort "$M/saw" | uniq -c | sed 's/^ *//')"
placeholder_back "$R" && ok "placeholder restored after all of them" || fail "placeholder restored after all of them" "$(cat "$R/$FILE")"

# spectra-scenario: build-and-install / Two builds at once in one tree take turns
# 19. git can leave a process behind: with core.fsmonitor it starts a daemon, which had the descriptor of the lock and
# held it for as long as it ran. Every later run waited for a run that had ended.
R="$TMPROOT/daemon"; new_repo "$R"; mkdir -p "$TMPROOT/fakebin"; REAL_GIT="$(command -v git)"
printf '#!/bin/bash\nsleep 40 > /dev/null 2>&1 &\necho $! >> "%s"\nexec "%s" "$@"\n' "$TMPROOT/daemons" "$REAL_GIT" > "$TMPROOT/fakebin/git"
chmod 755 "$TMPROOT/fakebin/git"
OUT="$(cd "$R" && PATH="$TMPROOT/fakebin:$PATH" ends_soon "$SCRIPT" "$FILE" -- cat "$FILE" 2>/dev/null)"
assert_eq "a run whose git leaves a process behind succeeds" 'enum BuildVersion { static let value = "v1.2.3" }' "$OUT"
kill -0 $(cat "$TMPROOT/daemons") 2>/dev/null && ok "that process still runs" || fail "that process still runs"
OUT="$(cd "$R" && ends_soon "$SCRIPT" "$FILE" -- cat "$FILE" 2>"$TMPROOT/daemon-stderr")"; CODE=$?
assert_eq "the next run does not wait for it" "0 " "$CODE $(grep waiting "$TMPROOT/daemon-stderr")"
kill $(cat "$TMPROOT/daemons") 2>/dev/null

# A run can be killed while git works. What is left then is git, and the shell that reads its answer.
for AT in rev-parse describe; do
  R="$TMPROOT/ingit-$AT"; new_repo "$R"; mkdir -p "$TMPROOT/slow-$AT"
  printf '#!/bin/bash\n[ "$1" = %s ] || exec "%s" "$@"\ntouch "%s"\nsleep 40\n' "$AT" "$REAL_GIT" "$TMPROOT/in-$AT" > "$TMPROOT/slow-$AT/git"
  chmod 755 "$TMPROOT/slow-$AT/git"
  ( cd "$R" && PATH="$TMPROOT/slow-$AT:$PATH" exec "$SCRIPT" "$FILE" -- true ) 2>/dev/null &
  PID=$!
  N=0; while [ $N -lt 400 ] && [ ! -f "$TMPROOT/in-$AT" ]; do sleep 0.05; N=$((N + 1)); done
  LEFT_RUNNING="$(pgrep -P "$PID" 2>/dev/null)"
  kill -KILL "$PID" 2>/dev/null; wait "$PID" 2>/dev/null
  [ -n "$LEFT_RUNNING" ] && kill -0 $LEFT_RUNNING 2>/dev/null && ok "what a run killed in git $AT had started is still there" || fail "what a run killed in git $AT had started is still there"
  OUT="$(cd "$R" && ends_soon "$SCRIPT" "$FILE" -- cat "$FILE" 2>&1)"
  assert_eq "the run after one that was killed in git $AT does not wait" 'enum BuildVersion { static let value = "v1.2.3" }' "$OUT"
  pkill -P "$(echo $LEFT_RUNNING | tr ' ' ',')" 2>/dev/null; kill $LEFT_RUNNING 2>/dev/null
done

# 20. a place where no lock can be taken is an error, and not a run that waits for ever
# (a pipe has no locks; a file system without them answers the same)
R="$TMPROOT/nolock"; new_repo "$R"; mkdir -p "$R/.build"; ln -s /dev/fd/8 "$R/.build/stamp-version.lockfile"
exec 8> >(cat > /dev/null)
ERR="$(cd "$R" && ends_soon "$SCRIPT" "$FILE" -- true 2>&1 >/dev/null)"; CODE=$?
exec 8>&-
assert_eq "a lock that cannot be taken ends the run" "2" "$CODE"
assert_match "it says so" "cannot lock .build/stamp-version.lockfile" "$ERR"
placeholder_back "$R" && ok "and the file was not stamped" || fail "and the file was not stamped" "$(cat "$R/$FILE")"
rm "$R/.build/stamp-version.lockfile"; mkdir "$R/.build/stamp-version.lockfile"
OUT="$(cd "$R" && ends_soon "$SCRIPT" "$FILE" -- echo ran 2>&1)"; CODE=$?
assert_eq "a lock file that cannot be opened ends the run, and its command is not run" "2 stamp-version: cannot open the lock .build/stamp-version.lockfile" "$CODE $OUT"
# A perl that fails (1), or none (127), is not another run that has the lock.
# (`ends_soon` is perl too, so only the script gets the other one)
for WRONG in 1 127; do
  R="$TMPROOT/perl-$WRONG"; new_repo "$R"; mkdir -p "$TMPROOT/noperl-$WRONG"
  printf '#!/bin/bash\nexit %s\n' "$WRONG" > "$TMPROOT/noperl-$WRONG/perl"; chmod 755 "$TMPROOT/noperl-$WRONG/perl"
  OUT="$(cd "$R" && ends_soon env PATH="$TMPROOT/noperl-$WRONG:$PATH" "$SCRIPT" "$FILE" -- echo ran 2>&1)"; CODE=$?
  assert_eq "a perl that ends with $WRONG ends the run, and its command is not run" "2 stamp-version: cannot lock .build/stamp-version.lockfile (perl ended with $WRONG)" "$CODE $OUT"
  placeholder_back "$R" && ok "and the file was not stamped (perl $WRONG)" || fail "and the file was not stamped (perl $WRONG)" "$(cat "$R/$FILE")"
done

# An environment that gives the files of perl a UTF-8 layer does not keep it from the lock.
for LAYER in PERL_UNICODE=SDA PERLIO=:utf8 PERL5OPT=-CSD; do
  R="$TMPROOT/layer-${LAYER%%=*}"; new_repo "$R"
  OUT="$(cd "$R" && ends_soon env "$LAYER" "$SCRIPT" "$FILE" -- cat "$FILE" 2>&1)"; CODE=$?
  assert_eq "a run with $LAYER gets the lock" '0 enum BuildVersion { static let value = "v1.2.3" }' "$CODE $OUT"
done

# 21. a run that ends puts the placeholder back first and releases the lock after that (#561). `cp` takes 2 seconds here,
# only for the restore of the first run, and the second run starts during it. In case 13 that moment is too short to meet.
# spectra-scenario: build-and-install / Two builds at once in one tree take turns
for END in "ends" "gets a TERM"; do
  R="$TMPROOT/order-${END%% *}"; new_repo "$R"; M="$TMPROOT/order-${END%% *}-marks"; mkdir -p "$M/bin"
  printf '#!/bin/bash\nif [ -f "%s" ]; then touch "%s"; sleep 2; fi\nexec /bin/cp "$@"\n' "$M/ends" "$M/restores" > "$M/bin/cp"; chmod 755 "$M/bin/cp"
  ( cd "$R" && PATH="$M/bin:$PATH" exec "$SCRIPT" "$FILE" -- /bin/bash -c "touch '$M/started'; while [ ! -f '$M/go' ]; do sleep 0.05; done; touch '$M/ends'" ) &
  PID=$!
  N=0; while [ $N -lt 400 ] && [ ! -f "$M/started" ]; do sleep 0.05; N=$((N + 1)); done
  if [ "$END" = ends ]; then touch "$M/go"; else touch "$M/ends"; kill -TERM "$PID"; fi
  N=0; while [ $N -lt 400 ] && [ ! -f "$M/restores" ]; do sleep 0.05; N=$((N + 1)); done
  OUT="$(cd "$R" && ends_soon "$SCRIPT" "$FILE" -- cat "$FILE" 2>"$M/stderr")"
  wait "$PID"; CODE=$?
  assert_eq "the first run that $END has its own status" "$([ "$END" = ends ] && echo 0 || echo 143)" "$CODE"
  assert_eq "a run that starts while one that $END restores the file sees the clean version" 'enum BuildVersion { static let value = "v1.2.3" }' "$OUT"
  grep -q "waiting for" "$M/stderr" && ok "it waited for the one that $END" || fail "it waited for the one that $END" "$(cat "$M/stderr")"
  grep -q "left behind" "$M/stderr" && fail "it found no stamp of the one that $END" "$(cat "$M/stderr")" || ok "it found no stamp of the one that $END"
  placeholder_back "$R" && ok "placeholder restored after the one that $END" || fail "placeholder restored after the one that $END" "$(cat "$R/$FILE")"
done

# 16. no case left a backup behind. Cases 6, 9, 12 and 14 use a TMPDIR of their own and check it
# themselves (12 keeps its backup on purpose); every other case used the suite's TMPDIR.
LEFT="$(ls "$TMPDIR" 2>/dev/null | grep -c '^stamp-version\.')"
assert_eq "no case left a backup file in the suite's TMPDIR" "0" "$LEFT"

# 17. wiring: `make build` goes through the wrapper, and the Makefile runs this suite under /bin/bash, the shell stamp-version.sh names
grep -Eq '^	/bin/bash scripts/stamp-version-test.sh' "$(dirname "$SCRIPT")/../Makefile" \
  && ok "make test-stamp-version runs the suite under /bin/bash" || fail "make test-stamp-version runs the suite under /bin/bash"
(cd "$(dirname "$SCRIPT")/.." && make -n build) 2>/dev/null | grep -Eq '^scripts/stamp-version.sh [^ ]+ -- swift build ' \
  && ok "make build goes through the wrapper" || fail "make build goes through the wrapper"

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
