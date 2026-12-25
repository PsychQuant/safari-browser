## Why

The fifth review of #281 found that no requirement said that a run ended by a signal leaves no temporary file, that a `perl` that ends with 1 for a reason of its own was taken for another run that has the lock, and that the second call of git was not covered by the test of a killed run.

## What Changes

- That another run has the lock is told by a status of its own (75). Whatever else `perl` ends with stops the run.
- The scenario about an interrupted build says that no temporary file is left. The one about two builds says that `.build` must stay.
- The test of a run killed in git is run for both calls of git.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `build-and-install`: an interrupted run leaves no temporary file, and a failing perl stops the run

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/stamp-version.sh, scripts/stamp-version-test.sh
  - New: (none)
  - Removed: (none)
