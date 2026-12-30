## Why

The review of #309 found that a build script or a version-specific manifest that is a link was not refused, that replaced dependency versions were refused only after signing, and that a record that cannot be read was reported as a difference.

## What Changes

- A tag that tracks a symbolic link outside `channel/` is refused.
- `Package.resolved` is held to its first hash before anything is signed.
- A rehearsal that cannot be read counts as none.

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/release.sh, scripts/release-test.sh, scripts/stamp-version-test.sh, docs/release.md, CHANGELOG.md
