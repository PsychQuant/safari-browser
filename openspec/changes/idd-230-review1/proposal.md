## Why

The first review of #230 found that an address in the log was cut at 200 characters, that a message inside a result is shortened although the requirement said it is not, that a backslash counts as a slash without a word about it, and that a part of a `data:` address and credentials far into a long result could stay.

## What Changes

- An address is shortened by its parts only, not for its length.
- What follows `data:` or `javascript:` is taken away whole.
- A long result is searched up to the end of an address, not into the middle of one.
- The requirement says what happens to messages and to backslashes.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: what an address is, and what happens to a message inside a result
- `document-targeting`: where the rule for the result field stands

## Impact

- Affected specs: persistent-daemon, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/URLText.swift, Sources/SafariBrowser/Daemon/DaemonLog.swift, Tests/SafariBrowserTests/DaemonLogAddressTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
