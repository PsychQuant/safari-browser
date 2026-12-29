## Why

The fourth review of #544, #550, #551, #552, #558, #560 and #567 found no wrong behaviour. An Example about `snapshot` was not held by its test, the specification and the changelog said too little about which fields print a value, and the use of the file dialog outside of a test was held only in part (#567).

## What Changes

- The specification of `snapshot` says which texts of an element count, that a `<label>` element does not, and which forms of the output print a value.
- The changelog says that a password was printed also for a field with a `<label>`.
- One more scenario about a client that left names the requirement that says when a marked title is put back.
- Tests hold that a value is printed once, that the program itself starts without a stand-in for the file dialog, and that no window is asked for its Space when the one in front cannot be read.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `snapshot`: which texts of an element count, and which forms of the output print a value
- `persistent-daemon`: the scenario about what is owed to the page names the one about a title that is put back

## Impact

- Affected specs: snapshot, persistent-daemon
- Affected code:
  - Modified: Tests/SafariBrowserTests/SnapshotPasswordTests.swift, Tests/SafariBrowserTests/FileDialogDiagnosticsTests.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
