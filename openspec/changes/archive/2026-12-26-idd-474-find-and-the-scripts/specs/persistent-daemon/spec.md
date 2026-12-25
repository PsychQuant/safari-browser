## MODIFIED Requirements

### Requirement: Version handshake refuses mismatched client

Upon each new client connection, the daemon SHALL send a handshake message containing its build identifier: the version stamped into the binary and, since #320, the `LC_UUID` of the running binary (`image`, 32 lowercase hexadecimal digits, read from the image in memory, because `self-update` replaces the file while old processes run). The binary is the program itself, not a library that `DYLD_INSERT_LIBRARIES` has loaded before it. The client SHALL compare it with its own identifier. When both sides name their binary, they SHALL match exactly when it is the same one, whatever the stamps say. When a side does not (a daemon or a client from before #320, a binary whose `LC_UUID` cannot be read, or one of the variables below set), they SHALL match when the stamps are the same and neither is dirty. The field was added to the handshake and nothing was taken from it, so a client from #304 on can still decode it; an `image` in any other form SHALL make the handshake invalid. When they do not match, the client SHALL NOT send the request and SHALL invoke the stateless fallback path with a `[daemon fallback: remote versionMismatch: daemon <identifier>, client <identifier>]` stderr warning. The comparison happens in the client only; the daemon is not told the client's identifier. Exactly two methods are exempt, because they do not depend on the build: a client SHALL send `daemon.shutdown` and `daemon.status` whatever the identifiers, as long as the handshake decodes, so its `daemon stop` and `daemon status` reach a daemon of any build; `daemon status` SHALL then add a stderr note that names both identifiers and says what is wrong (another build; a dirty daemon that does not name its binary; or a dirty CLI that does not, which runs every command stateless except these two), and when the stamps of the two are the same, this note and the warning above SHALL add the first eight digits of each `image`, and SHALL keep its stdout unchanged. The exemption is a closed list: a lifecycle method added to the daemon later is not exempt until it is added to the list. Clients from before #304 do not have the exemption, so they cannot stop or query a newer stamped daemon (a newer unstamped daemon announces the same identifier they do, and matches): stop it with a newer binary, or let it reach its idle timeout (a refused connection sends no request and does not reset the idle timer).

The build identifier SHALL come from the build version stamped into the binary (`git describe --tags --match 'v[0-9]*' --always --dirty`, see `cli-version`), read from the right: a trailing `-dirty` SHALL set the dirty flag; then `<tag>-N-g<hash>` (hash of 4 to 64 lowercase hex digits) SHALL map to semver `<tag>` without its leading `v` and commit `<hash>`; a bare hash SHALL map to semver `0.0.0` and that hash; any other stamp is the tag itself and SHALL map to semver `<tag>` without its leading `v` and commit `<tag>` (so `v2.7.0` → `2.7.0`, `v2.7.0`; `v2.8.0-rc1` → `2.8.0-rc1`, `v2.8.0-rc1`). All of these SHALL carry vendor `git`. Only an unstamped build (`unknown`) SHALL keep the identifier `1.0.0`, `unknown`, not dirty, vendor `source`; no other stamp SHALL fall back to it. Each of `SAFARI_BROWSER_BUILD_SEMVER`, `SAFARI_BROWSER_BUILD_COMMIT`, `SAFARI_BROWSER_BUILD_DIRTY` (`1` sets the flag, `0` clears it, any other value leaves it as the stamp says) and `SAFARI_BROWSER_BUILD_VENDOR` (an unknown value means `source`) that is set to a non-empty value SHALL override its own field only, and SHALL leave `image` out, because with it the binary would decide and the variable would do nothing. A `SAFARI_BROWSER_BUILD_DIRTY` other than `1` and `0` overrides nothing and SHALL NOT leave it out. (#304: before this, nothing set the variables, every build identified as `1.0.0+unknown(source)`, and an old daemon silently served a new CLI.)

Limits: two builds of the same source can get different `LC_UUID`s, and a Universal binary has one for each architecture, so a client under Rosetta and an arm64 daemon of the same file do not match: the command then runs stateless, which is slower and never wrong. What follows is about the stamp, so it holds where a side does not name its binary. All unstamped builds (a plain `swift build` such as `make build-debug`, a source tree without `.git`) share one stamp, and are not dirty unless `SAFARI_BROWSER_BUILD_DIRTY` is `1` or a stamp left behind (see below) is dirty, so the scenarios below do not detect a change between two of them. Every build from before #304, stamped or not, announces that same unstamped identifier, so it matches an unstamped build from after #304 in both directions (an old stamped daemon can serve a new `swift build` CLI with old code). Builds with the same stamp also share one identifier when they differ in what the stamp does not record: a stamp left in `BuildVersion.swift` by a stamping run killed with SIGKILL is carried by later unstamped builds until the next `make build`, or a target built on it, puts the placeholder back first (#281; `make release-signed` refuses such a tree instead), and dependency versions (`Package.resolved` is not tracked) and the toolchain are not part of it. For stamped builds, the dirty flag is that of `git describe --dirty`: it is set by any change to a tracked file anywhere in the working tree, including files that are not compiled, and it is not set by untracked source files.

#### Scenario: Two different builds mismatch

- **WHEN** a daemon stamped `v2.7.0-2-gbfc830c` receives a connection from a client stamped `v2.7.0` (or from a client of any other commit)
- **THEN** the identifiers differ, the client sends nothing, prints `[daemon fallback: remote versionMismatch: daemon 2.7.0+bfc830c(git), client 2.7.0+v2.7.0(git)]` and runs the command stateless

#### Scenario: The binary decides when both sides name it

- **WHEN** a client connects to a daemon and both handshakes name their binary
- **THEN** the client sends its request exactly when it is the same binary

##### Example: which builds match

| Daemon | Client | Match |
| ------ | ------ | ----- |
| binary A, dirty | binary A, dirty | yes |
| binary A, commit `abc1234` | binary A, commit `def5678` | yes |
| binary A, commit `abc1234` | binary B, commit `abc1234` | no |
| no binary named, commit `abc1234` | binary A, commit `abc1234` | yes |
| no binary named, dirty | binary A, dirty | no |
| binary A, commit `abc1234` | no binary named, commit `def5678` | no |

##### Example: what the handshake carries

- **GIVEN** a build whose `LC_UUID` is `a1a1…a1`
- **WHEN** it sends its handshake
- **THEN** `version` has `semver`, `commit`, `dirty`, `vendor` and `image`, and without an image it has the first four
- **AND** an `image` that is empty, longer, in capitals, a number or `null` makes the handshake invalid

##### Example: where the image comes from

- **GIVEN** no variable that overrides the stamp, or an empty one, whichever of the four it is
- **WHEN** the identifier is made
- **THEN** it has the `LC_UUID` of the running binary
- **AND** with any of the four variables set, `SAFARI_BROWSER_BUILD_DIRTY` to `1` or `0`, or an `LC_UUID` that cannot be read, it has none

##### Example: a library loaded first

- **GIVEN** `DYLD_INSERT_LIBRARIES` with a library of the system, and a build that macOS lets it be loaded into
- **WHEN** the program names its binary
- **THEN** it is the `LC_UUID` of the program's file, not that of the library

##### Example: a file that was replaced

- **GIVEN** a daemon that runs and has had no client yet
- **WHEN** another binary is put in the place of its file, and then the first client connects
- **THEN** the handshake has the `LC_UUID` of the binary that runs, not that of the file

##### Example: what the warning says

- **GIVEN** a daemon and a CLI of one stamp and two binaries
- **WHEN** `js` is sent to it
- **THEN** nothing is sent, and the warning has the first eight digits of both binaries
- **AND** when the stamps differ, nothing is sent either, and the digits are left out

##### Example: what the note says

- **GIVEN** a daemon and a CLI of one dirty stamp and two binaries
- **WHEN** the user runs `safari-browser daemon status`
- **THEN** the note names both binaries, calls the daemon another build and says to restart it, because then they match
- **AND** when the stamps differ, the digits of the binaries are left out

#### Scenario: Two prerelease builds mismatch

- **WHEN** a daemon stamped `v2.8.0-rc1` receives a connection from a client stamped `v2.8.0-rc2`, or from a client stamped `v2.8.0-rc1-3-gabc1234`
- **THEN** the identifiers differ and the client falls back to stateless

#### Scenario: Lifecycle requests cross a build mismatch

- **WHEN** a client that includes #304 runs `safari-browser daemon stop` or `safari-browser daemon status` against a daemon of another build
- **THEN** the client sends `daemon.shutdown` or `daemon.status` anyway, the daemon stops or reports its status, and `daemon status` also prints a stderr note naming both identifiers

#### Scenario: An older client cannot stop a newer stamped daemon

- **WHEN** a client from before #304 runs `safari-browser daemon stop` against a stamped daemon that includes #304
- **THEN** that client refuses before sending, and the daemon keeps running until a client that includes #304 stops it or its idle timeout ends it

#### Scenario: Upgrading CLI while old daemon runs

- **WHEN** the user upgrades the `safari-browser` binary, to a clean stamped build that includes #304, while a daemon from the prior version is still running
- **THEN** the first command from the new binary gets a version mismatch, falls back to stateless, and the user can run `safari-browser daemon stop` followed by `safari-browser daemon start` to bring the daemon up to date
