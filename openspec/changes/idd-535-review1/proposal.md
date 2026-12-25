## Why

The first review of #528, #535, #536, #537, #538, #541, #543 and #546 found one HIGH: on a Mac with the font SF Pro, Swift Testing writes another symbol than ◇ in front of a test that starts, so a test that hangs was not named any more. When `swift` ended while the call stacks were read, the processes below it went on. Call stacks that were read were thrown away when a later one took too long, and nothing said which were missing. What the run wrote meanwhile was in no file. A whole start or end line in an issue or a comment was still counted. One sentence of `page-visibility` was wrong, and tests were marked with Examples that they did not run.

## What Changes

- The tests are run with `SWT_SF_SYMBOLS_ENABLED=0`, and a line that has words of a test in it is taken whole.
- The processes that a silent run had when it was looked at are ended also when `swift` has ended meanwhile, each only when it is still the one that was started then.
- Each call stack that was read is kept; stderr names the processes without one, with the reason. One that takes too long gets half of the time that is left.
- What the run writes while it is looked at is passed on and kept.
- `page-visibility` says which address counts with `--url-regex`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `unit-tests`: the symbols of Swift Testing, what of the look at a silent run is kept, and which processes are ended
- `page-visibility`: the address that counts with `--url-regex`

## Impact

- Affected specs: unit-tests, page-visibility
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py, Tests/SafariBrowserTests/PageVisibilityTests.swift
  - New: (none)
  - Removed: (none)
