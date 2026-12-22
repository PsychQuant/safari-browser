## Why

The review of #309 found inputs for which the isolated release build refused a valid tag, shipped a copy of `Package.resolved` other than the one it had checked, or did things the specification did not say.

## What Changes

- The clone is put on the commit read at the start, not on whatever carries the tag's name.
- `Package.resolved` and its hash come from the copy taken before the build; the identifier the signature is held to comes from the clone.
- The binary cannot take the name of another file of the output, and the output cannot lie in the folder that is deleted.
- `SWIFTPM_BUILD_DIR` no longer moves the products out of the clone.
- The git configuration and attributes of the user and the system do not apply to the clone, a tag that tracks SwiftPM configuration is refused, and `SWIFT_EXEC` does not reach the build.
- The signature guard that runs is a copy taken before the build, a cdhash is recorded only when it is one, and the tag is looked at once more after Apple has answered.
- The specification says which git variables are ignored, when the script refuses, and what it says about a rehearsal.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `build-and-install`: "A release is built from its tag alone"

## Impact

- Affected specs: `build-and-install`
- Affected code:
  - Modified: `scripts/release.sh`, `scripts/release-test.sh`, `scripts/stamp-version-test.sh`, `docs/release.md`, `CLAUDE.md`
  - New: (none)
  - Removed: (none)
