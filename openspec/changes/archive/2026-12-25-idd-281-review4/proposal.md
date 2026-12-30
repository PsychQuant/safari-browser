## Why

The fourth review of #281 found that one test depended on the speed of the machine and could pass without the safeguard it is for, that no requirement said what happens where no lock can be taken, and that a run killed while git works still kept the lock until git ended.

## What Changes

- The shell that reads the answer of git gives the lock up before git starts, so a run killed in between does not keep it.
- The test of a killed run waits until its command runs. New tests cover a run killed in git, a lock file that cannot be opened, and the pid that the lock file holds.
- A signal that comes while the stamp is being written leaves no temporary file.
- The specification says that a run stops where no lock can be taken. The changelog of v2.10.0 is as it was; the lock has an entry of its own under Unreleased.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `build-and-install`: a stamping run stops, before it builds, where no lock can be taken

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/stamp-version.sh, scripts/stamp-version-test.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
