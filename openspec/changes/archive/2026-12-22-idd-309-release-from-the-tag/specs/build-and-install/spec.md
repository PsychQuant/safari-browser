## ADDED Requirements

### Requirement: A release is built from its tag alone

`scripts/release.sh` SHALL compile the release in a fresh clone of the release tag at `.build/release-checkout/src` and SHALL NOT compile in the checkout it is run from. It SHALL refuse to start when that folder already exists, and SHALL delete the folder it made when it ends, except when it is killed by a signal no trap sees. What it takes from the checkout (`Package.resolved`, the entitlements) it SHALL take before the build. After the build and before anything is signed it SHALL refuse when the tag no longer names the commit `HEAD` was at when the run started, when the clone is at another commit, or when `git status` in the clone reports a change; it SHALL look at the tag again before it submits to Apple.

Dependencies SHALL be built at the versions of the `Package.resolved` of the checkout, with SwiftPM forbidden to resolve others and with an empty SwiftPM configuration folder. Without that file the script SHALL refuse before the build. The file is not tracked, so the tag alone does not determine the versions.

The output directory SHALL hold that `Package.resolved` and a file `PROVENANCE` with the lines `tag`, `commit`, `swift`, `macos-sdk`, `package-resolved-sha256`, `cdhash-arm64`, `cdhash-x86_64` and `sha256`. When `NOTARIZE=1` and a rehearsal of the same tag is there, the script SHALL compare the two before it submits, `sha256` left out, and print a warning with the differing lines when they differ; a difference SHALL NOT stop the run.

#### Scenario: The live checkout changes while the release is built

- **WHEN** another session commits, switches the branch and edits a tracked file in the checkout during the build
- **THEN** the run succeeds, the compiled files are those of the tag, and `PROVENANCE` names the tag's commit

##### Example: a commit during the build

- **GIVEN** tag `v1.2.3` on a commit where `other.txt` holds `a`
- **WHEN** `other.txt` is changed and committed in the checkout while the build runs
- **THEN** the build saw `other.txt` with `a`, and `.build/release-checkout` is gone afterwards

#### Scenario: The tag moves while the release is built

- **WHEN** the release tag is moved to another commit during the build
- **THEN** the script fails, nothing is signed, and the output directory is not left behind

##### Example: a moved tag

- **GIVEN** a release build of tag `v1.2.3`
- **WHEN** `git tag -f v1.2.3` moves the tag to a new commit during the build
- **THEN** the message says that `v1.2.3 no longer points at` the commit that was built

#### Scenario: No dependency versions to build with

- **WHEN** the checkout has no `Package.resolved`
- **THEN** the script fails before the build and names `swift package resolve`

##### Example: a missing file

- **GIVEN** a clean checkout on its release tag, without `Package.resolved`
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero and `swift build` was not called

#### Scenario: The release differs from its rehearsal

- **WHEN** a release is built with another toolchain than the rehearsal of the same tag
- **THEN** a warning shows the lines that differ, and the run goes on

##### Example: another Swift version

- **GIVEN** a rehearsal made with Swift 9.9
- **WHEN** the same tag is built with `NOTARIZE=1` and Swift 10.0
- **THEN** standard error holds `differs from the rehearsal` and the new version, and the exit code is 0

## MODIFIED Requirements

### Requirement: Build via Makefile

The system SHALL provide a Makefile with a `build` target that runs `swift build -c release`. Before the compiler runs, the target SHALL stamp the build version into the tracked `Sources/SafariBrowser/BuildVersion.swift` through `scripts/stamp-version.sh`, and SHALL restore the tracked placeholder when the build ends, whether the build succeeded, failed, or was interrupted. The `install` and `install-signed` targets depend on `build` and therefore stamp as well.

#### Scenario: Build the project

- **WHEN** user runs `make build` in the repo root
- **THEN** `swift build -c release` executes and produces `.build/release/safari-browser`

#### Scenario: The built binary carries the version

- **WHEN** user runs `make build` in a git checkout
- **THEN** `.build/release/safari-browser --version` prints the output of `git describe --tags --match 'v[0-9]*' --always --dirty` computed before stamping

#### Scenario: The working tree is left unchanged by a successful build

- **GIVEN** a clean working tree
- **WHEN** user runs `make build` and it succeeds
- **THEN** `git status --porcelain` prints nothing

#### Scenario: The working tree is left unchanged by a failed build

- **GIVEN** a clean working tree and a build that fails during compilation
- **WHEN** user runs `make build`
- **THEN** `make build` exits non-zero and `Sources/SafariBrowser/BuildVersion.swift` has its tracked placeholder content again

#### Scenario: The working tree is left unchanged by an interrupted build

- **GIVEN** a build in progress
- **WHEN** the build receives an interrupt or termination signal
- **THEN** `Sources/SafariBrowser/BuildVersion.swift` has its tracked placeholder content again

#### Scenario: Two builds at once in one tree take turns

- **GIVEN** a stamping run (`make build`) in progress in a working tree
- **WHEN** a second stamping run starts in the same tree
- **THEN** the second run waits, saying which process it waits for, until the first has put the placeholder back, through the lock directory `.build/stamp-version.lock` (#281)
- **AND** the second run stamps the version of the tree without the first run's stamp, so not `-dirty` because of it
- **AND** when both have ended, `Sources/SafariBrowser/BuildVersion.swift` has its tracked placeholder content again

#### Scenario: A stamp left by a killed build does not outlive the next build

- **GIVEN** a stamping run that was killed with SIGKILL, which no trap sees, so its stamp and its lock were left in the tree
- **WHEN** the next stamping run starts in that tree
- **THEN** it takes over the lock of the process that is no longer running, puts the tracked placeholder back before it describes the tree, says so on stderr, and stamps the version of the tree without that stamp
- **AND** when it ends, `Sources/SafariBrowser/BuildVersion.swift` has its tracked content again; a stamp replaces only the value of the `static let value = "..."` line, so the rest of the file is kept throughout
- **AND** a value other than `unknown` found there while the lock is held is treated as such a leftover; the tracked placeholder value is `unknown`
