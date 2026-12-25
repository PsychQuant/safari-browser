## Why

The fourth review of #230 found three sentences that say more than the program does, and that no test held that the message of a failed request loses the query of an address.

## What Changes

- The README and the changelog say what can still be in the log: a piece of the code that an error of `js` quotes, and the address that was given with `--url` in the `error` of a request.
- The specification says that only a double quote ends an address or makes `data:` text.
- A test holds that the message of a failed request is shortened.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: which quote ends an address, and what the `error` of a line keeps

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Tests/SafariBrowserTests/DaemonLogAddressTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
