## Why

The script deleted `.build/release-checkout` by its name at the end. After a `make clean` while Apple looked at the binary, a folder of that name could be another release's. The specification also said that the clone is not needed once the binary is signed, while the check of the signature still ran from it.

## What Changes

- The clone is deleted once the signature is checked, before anything is sent to Apple, and the script does not come back to it.
- Tests for that, for a tracked symbolic link in a folder that no other test names, and for a rehearsal record that is a symbolic link.
- The changelog says for which addresses the printed check asks the repository of the push.

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/release.sh, scripts/release-test.sh, docs/release.md, CHANGELOG.md
