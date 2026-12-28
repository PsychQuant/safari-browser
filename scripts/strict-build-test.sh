#!/bin/bash
# Tests of strict-build.sh on a small package, with the real compiler (#438).
set -u
set +e # a caller can hand down errexit in SHELLOPTS, and most cases here fail on purpose
unset CDPATH
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$(mktemp -d "${TMPDIR:-/tmp}/sb-test.XXXXXX")" || exit 2 # no "strict" in the name: a check looks for that folder
DIR="$(cd "$DIR" && pwd)" || exit 2 # TMPDIR can be relative
trap 'rm -rf "$DIR"' EXIT
FAILED=0
check() { # label, command...
  local label="$1"; shift
  if "$@"; then echo "  ok   $label"; else echo "  FAIL $label"; FAILED=1; sed 's/^/       /' "$DIR/log"; fi
}
package() { # body of the library, body of the test
  mkdir -p "$DIR/Sources/Lib" "$DIR/Tests/LibTests" "$DIR/scripts"
  cp "$REPO/scripts/strict-build.sh" "$DIR/scripts/"
  printf '%s\n' '// swift-tools-version:6.0' 'import PackageDescription' \
    'let package = Package(name: "Lib", targets: [.target(name: "Lib"), .testTarget(name: "LibTests", dependencies: ["Lib"])])' > "$DIR/Package.swift"
  printf 'public func lib() {\n%s\n}\n' "$1" > "$DIR/Sources/Lib/Lib.swift"
  printf 'import XCTest\nimport Lib\nfinal class T: XCTestCase { func testLib() {\nlib()\n%s\n} }\n' "$2" > "$DIR/Tests/LibTests/T.swift"
}
run() { bash "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1; RC=$?; }

# make test-all runs it, after everything else
env -u MAKEFLAGS -u MFLAGS -u MAKELEVEL make -C "$REPO" -n test-all > "$DIR/log" 2>&1
check "make test-all runs the signature tests" grep -q 'install-signature-test' "$DIR/log"
check "and the strict build after them" [ "$(grep -o 'install-signature-test\|scripts/strict-build\.sh' "$DIR/log" | tail -1)" = scripts/strict-build.sh ]

mkdir -p "$DIR/.build"; echo kept > "$DIR/.build/marker" # the usual build of the package
package '' ''
run
check "code without warnings passes" [ "$RC" = 0 ]

# the same warning in the same macro, at two places
# spectra-scenario: build-and-install / A warning in a macro / two classes with the same deprecated type
package '}
@available(*, deprecated) public struct Old { public init() {} }
@available(macOS 14, *) @Observable public final class A { var x: Old? }
@available(macOS 14, *) @Observable public final class B { var x: Old? }
func rest() {' ''
perl -pi -e 's/^public func lib/import Observation\npublic func lib/' "$DIR/Sources/Lib/Lib.swift"
run
# The first build prints what the compiler says as it is; the list comes after the second one.
sed '1,/building again without the flag/d' "$DIR/log" > "$DIR/list"
check "a warning in a macro is listed with each place where the macro is used" \
  sh -c '[ "$(grep -A1 "^macro expansion .*Old. is deprecated" "$1" | grep -o "Lib.swift:[56]:[0-9]*: note" | cut -d: -f2 | sort -u | tr "\n" " ")" = "5 6 " ]' - "$DIR/list"
check "in a build that ends well" grep -q "in that build (exit status 0)" "$DIR/list"
check "and each is counted once" grep -q ": $(grep -c '^[^[:space:]].*warning: .*Old. is deprecated' "$DIR/list") warning(s) in that build" "$DIR/list"

package 'let inLibrary = 1' 'let inTests = 1'
run
check "warnings fail" [ "$RC" = 1 ]
check "the library's warning is listed" grep -q "Lib.swift:2:5: warning:.*inLibrary" "$DIR/log"
check "and the one of the tests, which the strict build never reached" grep -q "T.swift:5:5: warning:.*inTests" "$DIR/log"
check "with their number" grep -q "2 warning(s)" "$DIR/log"
run
check "a second run lists them again" grep -q "2 warning(s)" "$DIR/log"
check "the usual build is left alone" [ "$(cd "$DIR/.build" && echo *)" = marker ]

package '' 'let inTests = 1'
run
check "a warning only in the tests fails" [ "$RC" = 1 ]
check "and is listed" grep -q "1 warning(s)" "$DIR/log"

# the library warns and the tests do not compile: the second build fails too
package 'let inLibrary = 1' 'let broken: Int = "x"'
run
check "a warning next to code that does not compile fails" [ "$RC" = 1 ]
check "the warning is listed" grep -q "Lib.swift:2:5: warning:.*inLibrary" "$DIR/log"
check "and so is the error that only the second build reached" grep -q "T.swift:5:.*error:" "$DIR/log"
check "the list says what it can miss" grep -q "had not compiled by then are missing" "$DIR/log"
check "with the toolchain" grep -qi "swift version" "$DIR/log"

# an error that only the second build reaches and that takes several lines
package 'let inLibrary = 1' '}
protocol P { func missingFunction() }
struct S: P {}
func rest() {'
run
check "the lines after an error are kept" grep -q "note:.*missingFunction" "$DIR/log"

# an error that speaks of a warning
package 'let inLibrary = 1' '}
@available(*, unavailable, message: "warning: not one") func gone() {}
func useGone() { gone()'
run
check "the error is there" grep -q "error:.*warning: not one" "$DIR/log"
check "and is not counted as a warning" grep -q "1 warning(s)" "$DIR/log"

# the strict build cannot run, and the code has a warning
package 'let inLibrary = 1' ''
mkdir "$DIR/bin"
printf '%s\n' '#!/bin/bash' 'case " $* " in *" -warnings-as-errors "*) echo "error: no room for the strict build"; exit 1 ;; esac' "exec \"$(command -v swift)\" \"\$@\"" > "$DIR/bin/swift"
chmod +x "$DIR/bin/swift"
PATH="$DIR/bin:$PATH" bash "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1; RC=$?
rm -r "$DIR/bin"
check "a strict build that cannot run fails" [ "$RC" = 1 ]
check "with the reason it could not" grep -q "error: no room for the strict build" "$DIR/log"
check "and the warnings of the other build" grep -q "1 warning(s)" "$DIR/log"

# something else is where the folder should be
rm -rf "$DIR/.build/strict"; : > "$DIR/.build/strict"
run
check "a file in the place of the folder is no obstacle" grep -q "Lib.swift:2:5: error:.*inLibrary" "$DIR/log"

# a warning that belongs to no line of code comes from the package manager
package '' ''
printf 'x\n' > "$DIR/Sources/Lib/stray.txt"
run
check "a file the package does not handle is a warning too" [ "$RC" = 1 ]
check "and is listed" grep -q "^warning: .*unhandled" "$DIR/log"
check "with the file, which is on a line of its own" grep -q "^ .*stray.txt" "$DIR/log"
rm -f "$DIR/Sources/Lib/stray.txt"

# what a line says first decides what it is
eval "$(sed -n '/^warnings() {/,/^}/p' "$DIR/scripts/strict-build.sh")"
GOT="$(printf '%s\n' 'error: warning: not one' 'warning: error: one' 'warning: files' '    /a' 'warning: files' '    /b' 'warning: files' '    /b' '/x.swift:1:2: warning: two' ' 1 | code' '   |  `- warning: two' '2 | say("x:3: warning: not one")' 'macro expansion #m:1:2: warning: in it' '`- /x.swift:5:6: note: expanded code originates here' '3 | #m' 'macro expansion #m:1:2: warning: in it' '`- /x.swift:7:6: note: expanded code originates here' 'macro expansion #m:1:2: warning: in it' '`- /x.swift:7:6: note: expanded code originates here' ' 7 | #m' '   +--- macro expansion #m ---' '   |1 | it' '   +---' '10 | }' '/x.swift:1:2: error: a: warning: b' '/x.swift:1:2: note: see warning: c' 'warning: files' '    /a|b' '/t: error: u/x.swift:3:4: warning: three' 'ld: warning: four' 'warning: see /x.swift:1:2: error: five' 'error: see /x.swift:1:2: warning: not one' 'warning: six' '' 'warning: six' '/a b/Package.swift: T-product: ld: warning: seven' 'ld: note: warning: not one' | warnings)"
WANT="$(printf '%s\n' 'warning: error: one' 'warning: files' '    /a' 'warning: files' '    /b' '/x.swift:1:2: warning: two' 'macro expansion #m:1:2: warning: in it' '`- /x.swift:5:6: note: expanded code originates here' 'macro expansion #m:1:2: warning: in it' '`- /x.swift:7:6: note: expanded code originates here' 'warning: files' '    /a|b' '/t: error: u/x.swift:3:4: warning: three' 'ld: warning: four' 'warning: see /x.swift:1:2: error: five' 'warning: six' '/a b/Package.swift: T-product: ld: warning: seven')"
printf '%s\n' "$GOT" > "$DIR/log"
check "warnings are told from errors, keep their lines and are listed once" [ "$GOT" = "$WANT" ]

# a toolchain that only prints the package manager's warning, and a caller with errexit
mkdir "$DIR/bin"
printf '%s\n' '#!/bin/bash' 'echo "warning: found 1 file(s) which are unhandled"; echo "    /stray.txt"' > "$DIR/bin/swift"
chmod +x "$DIR/bin/swift"
PATH="$DIR/bin:$PATH" bash "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1; RC=$?
check "a warning in a build that passes fails" [ "$RC" = 1 ]
check "with the warning and its file" grep -q "/stray.txt" "$DIR/log"
check "and the toolchain" grep -q "with .*unhandled" "$DIR/log"
PERL5OPT=-MNoSuchModuleOfStrictBuild PATH="$DIR/bin:$PATH" bash "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1; RC=$?
check "a perl that does not run ends the run" [ "$RC" = 2 ]
# ... also one that fails only at one of the places where the output is read: -pe takes the colours out, -ne lists
for OPTION in pe ne; do
  printf '%s\n' '#!/bin/bash' "[ \"\$1\" != -$OPTION ] || exit 1" "exec \"$(PATH="${PATH#"$DIR/bin:"}" command -v perl)\" \"\$@\"" > "$DIR/bin/perl"
  chmod +x "$DIR/bin/perl"
  PATH="$DIR/bin:$PATH" bash "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1; RC=$?
  check "output that perl -$OPTION could not read is not taken for no warnings" [ "$RC" = 2 ]
  check "and it is said ($OPTION)" grep -q "could not be read" "$DIR/log"
done
# ... and that of the second build: its first reader is the second -pe of the run, and the list is made of it
printf '%s\n' '#!/bin/bash' 'case " $* " in *" -warnings-as-errors "*) exit 1 ;; esac; echo "warning: one"' > "$DIR/bin/swift"
for OPTION in pe ne; do
  printf '%s\n' '#!/bin/bash' "if [ \"\$1\" = -$OPTION ]; then echo >> \"\$COUNT\"; [ $OPTION = pe ] && [ \"\$(wc -l < \"\$COUNT\")\" -lt 2 ] || exit 1; fi" \
    "exec \"$(PATH="${PATH#"$DIR/bin:"}" command -v perl)\" \"\$@\"" > "$DIR/bin/perl"
  rm -f "$DIR/count"
  COUNT="$DIR/count" PATH="$DIR/bin:$PATH" bash "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1; RC=$?
  check "output of the second build that perl -$OPTION could not read ends the run" [ "$RC" = 2 ]
  check "after that build ($OPTION)" sh -c 'grep -q "building again" "$1" && grep -q "could not be read" "$1"' - "$DIR/log"
done
rm -r "$DIR/bin"
package 'let inLibrary = 1' ''
env SHELLOPTS=errexit bash "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1; RC=$?
check "an inherited errexit does not end it before the list" grep -q "1 warning(s)" "$DIR/log"
package '' ''

# the linker warns, the build passes, and a build that has nothing to do would not say it again
LINKER='s|dependencies: \["Lib"\]|$&, linkerSettings: [.unsafeFlags(["-L/no/such/directory"])]|'
perl -pi -e "$LINKER" "$DIR/Package.swift"
for TIME in first second; do
  run
  check "a warning of the linker fails the $TIME time" [ "$RC" = 1 ]
  check "and is listed the $TIME time" grep -q "ld: warning:.*no/such/directory" "$DIR/log"
done

# a run that was killed after its build leaves the folder, and a build in it would not warn again; the mark of an
# earlier run without warnings must be gone by then
perl -pi -e 's|, linkerSettings: \[\.unsafeFlags\(\["-L/no/such/directory"\]\)\]||' "$DIR/Package.swift"
run
check "without the linker's warning it passes again" [ "$RC" = 0 ]
perl -pi -e "$LINKER" "$DIR/Package.swift"
mkdir "$DIR/.build/strict-listing.killed"
REAL="$(command -v swift)"
mkdir "$DIR/bin"
printf '%s\n' '#!/bin/bash' "\"$REAL\" \"\$@\"; RC=\$?" '[ "$1" != build ] || kill -9 "$(cat "$TOKILL")"' 'exit $RC' > "$DIR/bin/swift"
chmod +x "$DIR/bin/swift"
TOKILL="$DIR/pid" PATH="$DIR/bin:$PATH" bash -c 'echo $$ > "$TOKILL"; exec bash "$1"' - "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1
rm -r "$DIR/bin"
check "a killed run leaves its folder" [ -d "$DIR/.build/strict" ]
run
check "a warning of the linker is seen after it" [ "$RC" = 1 ]
check "and is listed" grep -q "ld: warning:.*no/such/directory" "$DIR/log"
check "and the second build of a killed run is cleared away" [ ! -e "$DIR/.build/strict-listing.killed" ]

# two runs at once, also when git replaces the script in between, and when somebody deletes .build
# spectra-scenario: build-and-install / Two strict builds at once / the script is replaced, or .build is deleted
mkdir "$DIR/bin" # a first run that stays in its build until it is told to go on
# Stopped with Ctrl-C meanwhile, the stand-in goes on and ends, and with it the run that waits for its lock (#570).
trap 'mkdir -p "$DIR"; : > "$DIR/go"; [ -z "${FIRST:-}${SECOND:-}" ] || wait 2>/dev/null; rm -rf "$DIR"; exit 130' INT TERM HUP
printf '%s\n' '#!/bin/bash' '[ "$1" = build ] || exit 0; echo begins >> "$RUNS"; while [ ! -e "$GO" ]; do sleep 0.1; done; sleep 1; echo ends >> "$RUNS"' 'echo "warning: one"' > "$DIR/bin/swift"
chmod +x "$DIR/bin/swift"
for BETWEEN in 'mv -f "$DIR/scripts/new" "$DIR/scripts/strict-build.sh"' 'rm -rf "$DIR/.build"'; do
  rm -f "$DIR/go" "$DIR/first" "$DIR/log" "$DIR/runs"; cp "$DIR/scripts/strict-build.sh" "$DIR/scripts/new"
  SECOND=; RUNS="$DIR/runs" GO="$DIR/go" PATH="$DIR/bin:$PATH" bash "$DIR/scripts/strict-build.sh" > "$DIR/first" 2>&1 & FIRST=$!
  # It says so when it has the lock. One that ends without it is a failure below, and not a test that never ends.
  until grep -q "swift build" "$DIR/first" 2>/dev/null || ! kill -0 "$FIRST" 2>/dev/null; do sleep 0.1; done
  eval "$BETWEEN"
  RUNS="$DIR/runs" GO="$DIR/go" PATH="$DIR/bin:$PATH" bash "$DIR/scripts/strict-build.sh" > "$DIR/log" 2>&1 & SECOND=$!
  WAITED=no; for _ in $(seq 100); do grep -q "waiting for another run" "$DIR/log" 2>/dev/null && { WAITED=yes; break; }; sleep 0.1; done
  : > "$DIR/go"
  wait "$FIRST"; FIRST=$?; wait "$SECOND"; SECOND=$?
  check "the second of two runs says that it waits ($BETWEEN)" [ "$WAITED" = yes ]
  check "and builds when the first has ended ($BETWEEN)" [ "$(tr '\n' ' ' < "$DIR/runs")" = "begins ends begins ends " ]
  check "and both say the warning ($BETWEEN)" [ "$FIRST$SECOND$(cat "$DIR/log" "$DIR/first" | grep -c '^strict-build: .*with these warnings')" = 112 ]
done
trap - INT TERM HUP
rm -rf "$DIR/bin" "$DIR/scripts/new" "$DIR/runs"; mkdir -p "$DIR/.build"; echo kept > "$DIR/.build/marker"

# a program whose linker warning is said while something else fails the build is not done with: it warns again
# after the other thing is put right
package '' 'let inTests = 1'
mkdir -p "$DIR/Sources/tool"; echo 'print(1)' > "$DIR/Sources/tool/main.swift"
perl -pi -e 's|targets: \[|targets: [.executableTarget(name: "tool", linkerSettings: [.unsafeFlags(["-L/no/such/directory"])]), |' "$DIR/Package.swift"
run
check "a warning of the linker next to one of the compiler fails" [ "$RC" = 1 ]
perl -ni -e 'print unless /inTests/' "$DIR/Tests/LibTests/T.swift"
run
check "and still does when the other one is gone" [ "$RC" = 1 ]
check "with the linker's" grep -q "ld: warning:.*no/such/directory" "$DIR/log"
rm -r "$DIR/Sources/tool"

# SwiftPM keeps what it read from a manifest, and does not say again what it warned of
package 'let inLibrary = 1' ''
echo '#warning("in the manifest")' >> "$DIR/Package.swift"
for TIME in first second; do
  run
  check "a warning of Package.swift fails the $TIME time" [ "$RC" = 1 ]
  check "and is listed with the others the $TIME time" sh -c 'tail -8 "$1" | grep -q "warning:.*in the manifest" && grep -q "2 warning(s)" "$1"' - "$DIR/log"
done
package '' ''

mkdir -p "$DIR/elsewhere/scripts"
RC="$(cd "$DIR" && CDPATH="$DIR/elsewhere" bash scripts/strict-build.sh > "$DIR/log" 2>&1; echo $?)"
check "an inherited CDPATH does not lead it elsewhere" [ "$RC" = 0 ]
check "and prints no folder" sh -c '! grep -q "elsewhere\|^/" "$1"' - "$DIR/log"
check "nothing is left of the second build, and the usual one is untouched" [ "$(cd "$DIR/.build" && echo *)" = "marker strict" ]

package 'let broken: Int = "x"' ''
run
check "code that does not compile fails" [ "$RC" = 1 ]
check "with the compiler's error" grep -q "Lib.swift:2:.*error:" "$DIR/log"

[ "$FAILED" = 0 ] && echo "strict-build-test: passed" || { echo "strict-build-test: FAILED"; exit 1; }
