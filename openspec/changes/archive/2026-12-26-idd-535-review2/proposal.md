## Why

The second review of #528, #535, #536, #537, #538, #541, #543 and #546 found that the correction before it hid tests: when a test had written half a line with ➜, ↳ or ⎙ in it, the start or the end behind it was not seen, so the test that hung had no name. The later lines of an issue and a warning still started tests. A program for the call stacks that could not be started was said to have been too slow, Ctrl-C during the look left the processes of the run behind, and processes that nobody could list were not mentioned when `swift` had ended. Two Examples were not tested in full, one test said that it checks an old decoder and called the new one, and a sentence of the changelog was too wide.

## What Changes

- The symbols of a comment and of an attachment count only where the line begins, a line of XCTest is never one of them, and every line behind such a one that begins with two spaces belongs to it, that of a warning included.
- The reason for a missing call stack is that of the program that reads them.
- Nothing is left behind when the look cannot start or is interrupted.
- stderr says that processes may still run also when `swift` has ended meanwhile.
- The Examples that were not tested in full are, and the limit of eight call stacks is tested.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `unit-tests`: which lines hold words of a test, the reasons for a missing call stack, and a look that is interrupted or cannot start

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py, Tests/SafariBrowserTests/SourceFormEndToEndTests.swift, Sources/SafariBrowser/SafariBridge.swift (a comment), CHANGELOG.md
  - New: (none)
  - Removed: (none)
