## Why

The review of #309 found inputs of a caller (`CDPATH`, the default attributes file, links in the tag) that still reached the build, and printed commands that could name another repository or a branch.

## What Changes

- `CDPATH` and every attributes file of the user are left out.
- Links under `Sources/`, a linked rehearsal and a `DIST_DIR` through the release checkout are refused or ignored.
- The hash of `Package.resolved` is taken when it is copied, and checked against what is delivered.
- The printed push names the tag in full, and the repository as git resolves it.

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/release.sh, scripts/release-test.sh, docs/release.md, CHANGELOG.md
