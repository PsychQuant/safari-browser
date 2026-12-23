## 1. Tests first

- [x] 1.1 A release is built from its tag alone: cases 29 to 33 of `scripts/release-test.sh`, seen failing before the script changed.

## 2. Code

- [x] 2.1 `scripts/release.sh`: the clone, the checks after the build, the pinned dependencies, `PROVENANCE`, the comparison with the rehearsal.

## 3. Documents

- [x] 3.1 `docs/release.md`, `CLAUDE.md`, `CHANGELOG.md`; Build via Makefile: the release build is no longer an example of two builds in one tree.
