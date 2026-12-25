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
- **AND** the stamping run leaves none of its temporary files behind, also when the signal comes while it writes the stamp; only when the original cannot be put back does its copy stay, and the run says where (#281)

#### Scenario: Two builds at once in one tree take turns

- **GIVEN** a stamping run (`make build`) in progress in a working tree, whose `.build` is not removed meanwhile
- **WHEN** a second stamping run starts in the same tree
- **THEN** the second run waits, saying which process it waits for, until the first has put the placeholder back, through a lock on the file `.build/stamp-version.lockfile`, which the system releases when its owner ends, however it ends, because neither the command nor git, which can leave a process behind, gets it (#281)
- **AND** the second run stamps the version of the tree without the first run's stamp, so not `-dirty` because of it
- **AND** when both have ended, `Sources/SafariBrowser/BuildVersion.swift` has its tracked placeholder content again

#### Scenario: No lock can be taken

- **WHEN** the lock file cannot be opened, or a lock cannot be taken on it for another reason than that another run has it (a file system without such locks, no `perl`, or one that fails)
- **THEN** the stamping run says so and exits non-zero, does not change `Sources/SafariBrowser/BuildVersion.swift`, and does not run the build

#### Scenario: A stamp left by a killed build does not outlive the next build

- **GIVEN** a stamping run that was killed with SIGKILL, which no trap sees, so its stamp was left in the tree
- **WHEN** the next stamping run starts in that tree, or several start at the same moment
- **THEN** none waits for the killed one, also while what it started still runs, one after the other has the lock, and the first puts the tracked placeholder back before it describes the tree, says so on stderr, and stamps the version of the tree without that stamp
- **AND** when it ends, `Sources/SafariBrowser/BuildVersion.swift` has its tracked content again; a stamp replaces only the value of the `static let value = "..."` line, so the rest of the file is kept throughout
- **AND** a value other than `unknown` found there while the lock is held is treated as such a leftover; the tracked placeholder value is `unknown`
