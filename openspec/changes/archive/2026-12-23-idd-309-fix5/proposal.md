## Why

The review of #309 found that a release Apple had accepted was thrown away when someone cleaned `.build` during the wait: the script still wanted one small file from the clone. Smaller ones: an output folder inside the clone passed the check in other letters and was then deleted, a path that merely holds `github.com/o/r` was taken for that repository, and a second Ctrl-C left the clone behind.

## What Changes

- The `Package.resolved` to deliver is put aside before anything is signed.
- The output folder is compared with the clone by identity, not by name.
- `origin` is a github.com repository only when github.com is its host.
- The cleanup cannot be interrupted, and the look at the notary profile says what it is doing.
- Tests for these, and for four rules that no test held.

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/release.sh, scripts/release-test.sh, docs/release.md
