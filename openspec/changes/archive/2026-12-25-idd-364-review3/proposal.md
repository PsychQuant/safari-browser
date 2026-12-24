## Why

The third review of #364 found that the test for a window that closes could not tell which reading was kept, that the script counted the tabs once more after its last reading, and that the specification said two things about an error at the second look at the name.

## What Changes

- The test compares the title that was kept, and counts the reads and the counts of one, two and three readings.
- Nothing is counted after the third reading.
- The specification says from when on what was read is kept.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `window-enumeration`: how many events one reading takes, and from when on what was read is kept

## Impact

- Affected specs: window-enumeration
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/WindowProfileTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
