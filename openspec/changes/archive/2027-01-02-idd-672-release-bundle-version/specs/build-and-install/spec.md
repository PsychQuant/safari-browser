## ADDED Requirements

### Requirement: A release carries the version of its tag

`scripts/release.sh` SHALL stop before the build when `CFBundleVersion` in `Sources/SafariBrowser/Info.plist` is not the release tag without its leading `v`, letter for letter, a prerelease part included. The file it reads SHALL be the one of the tag, in the clone that is built, not the one of the checkout. The message SHALL name the file, the value it holds, or that it holds none, and the value the tag needs. The linker embeds that file in the binary, so a value nobody changed would ship the version of an earlier release without an error.

#### Scenario: The version was not changed

- **WHEN** the tag's `Info.plist` holds another `CFBundleVersion` than the tag, or none
- **THEN** the script fails before the build and leaves no output directory

##### Example: an earlier version

- **GIVEN** tag `v1.2.3` on a commit whose `Info.plist` holds `CFBundleVersion` `1.2.2`
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero, `swift build` was not called, and the message holds `Sources/SafariBrowser/Info.plist`, `1.2.2` and `1.2.3`

##### Example: no version at all

- **GIVEN** tag `v1.2.3` on a commit whose `Info.plist` has no `CFBundleVersion`
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero, `swift build` was not called, and the message says that `CFBundleVersion` is missing

##### Example: the version of the checkout

- **GIVEN** tag `v1.2.3` on a commit whose `Info.plist` holds `1.2.3`
- **WHEN** another session commits `1.2.4` in the checkout while the script starts
- **THEN** the release is built

#### Scenario: A prerelease tag

- **WHEN** the tag has a prerelease part
- **THEN** `CFBundleVersion` has to hold that part too

##### Example: the part is missing

- **GIVEN** tag `v1.2.3-rc.1` on a commit whose `Info.plist` holds `1.2.3`
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero and the message holds `1.2.3-rc.1`

##### Example: the part is there

- **GIVEN** tag `v1.2.3-rc.1` on a commit whose `Info.plist` holds `1.2.3-rc.1`
- **WHEN** `scripts/release.sh` runs
- **THEN** the release is built
