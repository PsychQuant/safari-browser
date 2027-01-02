## Why

`make release-signed` does not look at `CFBundleVersion` in `Sources/SafariBrowser/Info.plist`. When nobody changes it, the released binary carries the version of an earlier release, and nothing says so. Before v3.0.0 it still named a version that had not been published; a person saw it by chance (#672).

## What Changes

- `scripts/release.sh` compares `CFBundleVersion` of the tag's `Info.plist` with the tag without its `v`, and stops before the build when they differ. The message names the file, the value it has and the value it needs.

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/release.sh, scripts/release-test.sh, docs/release.md, CLAUDE.md, CHANGELOG.md
