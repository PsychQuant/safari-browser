## Why

The third review of #281 found that git kept the new lock: with core.fsmonitor it leaves a daemon behind, which had the descriptor, so every later build in that tree waited for a run that had ended.

## What Changes

- Neither git nor the command of a stamping run gets the descriptor of the lock.
- An error other than "another run has it" ends the run with a message. It was a wait for ever.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `build-and-install`: who does not hold the lock of the stamping script

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/stamp-version.sh, scripts/stamp-version-test.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
