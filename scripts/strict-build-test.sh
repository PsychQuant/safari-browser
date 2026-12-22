#!/bin/bash
# Tests of strict-build.sh on a small package, with the real compiler (#438).
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$(mktemp -d "${TMPDIR:-/tmp}/strict-build-test.XXXXXX")" || exit 2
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

package '' ''
run
check "code without warnings passes" [ "$RC" = 0 ]

package 'let inLibrary = 1' 'let inTests = 1'
run
check "warnings fail" [ "$RC" = 1 ]
check "the library's warning is listed" grep -q "Lib.swift:2:5: warning:.*inLibrary" "$DIR/log"
check "and the one of the tests, which the strict build never reached" grep -q "T.swift:5:5: warning:.*inTests" "$DIR/log"
check "with their number" grep -q "2 warning(s)" "$DIR/log"
run
check "a second run lists them again" grep -q "2 warning(s)" "$DIR/log"

package 'let broken: Int = "x"' ''
run
check "code that does not compile fails" [ "$RC" = 1 ]
check "with the compiler's error" grep -q "Lib.swift:2:.*error:" "$DIR/log"

[ "$FAILED" = 0 ] && echo "strict-build-test: passed" || { echo "strict-build-test: FAILED"; exit 1; }
