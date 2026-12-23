## Why

The review of #309 found that bash reads `release.sh` while it runs it, so that writing the file again during the build changed the signing and submission steps, although the documentation says that the scripts are taken at the start. It also found a test that fails under a UTF-8 locale, and several rules that no test held.

## What Changes

- The script is one group, which bash reads to its end first.
- The toolchain is asked before and after the build, and a difference stops the run.
- The printed check of the tag asks the repository the push goes to.
- The specification names the lines that say what the script is doing, and when the tag is looked at last.

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/release.sh, scripts/release-test.sh, docs/release.md, CHANGELOG.md
