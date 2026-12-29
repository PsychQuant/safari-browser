## ADDED Requirements

### Requirement: The strict build lists every warning

`make test-strict-build` SHALL compile Sources and the tests with warnings as errors, and SHALL fail when there is a warning, also one of the package manager, of `Package.swift` or of the linker. A strict build stops at the first module that has one, so on failure `scripts/strict-build.sh` SHALL build the package again from nothing without the flag, and print the output of the strict build, then the warnings of the second build, and their number. When the second build fails as well, its whole output SHALL be printed first, and the script SHALL say that warnings can be missing from the list.

A warning is a line that says so first, after the place in the code or the name of the program it comes from. An error or a note that quotes one is none, and neither is a line of quoted source. A warning is listed with the lines that belong to it: those that are indented, such as the file names of the package manager, and the one that says where a macro is used when the warning is in the macro. The same warning with the same lines is listed once, and the number counts each warning once, however many lines it has. Output that cannot be read SHALL end the run as a failure of its own (status 2), not count as no warnings.

One strict build runs at a time in a checkout, because they share folders. A second one SHALL say that it waits, and wait until the first ends, however it ends, also when the script is replaced or `.build` is deleted in between.

#### Scenario: A warning in a macro

- **WHEN** the same warning is in a macro that is used at two places
- **THEN** it is listed with each of the two places, and counted twice

##### Example: two classes with the same deprecated type

- **GIVEN** two `@Observable` classes in one file, on lines 5 and 6, each with a variable of a deprecated type
- **WHEN** the strict build fails and the package is built again
- **THEN** the list names lines 5 and 6 as the places where the macro is used, and the number is that of the warnings and not of the lines

#### Scenario: Two strict builds at once

- **WHEN** a second strict build is started in a checkout while the first builds
- **THEN** it says that it waits for another run, and both end with the warnings of the code

##### Example: the script is replaced, or .build is deleted

- **GIVEN** a first run that has started to build
- **WHEN** `scripts/strict-build.sh` is replaced by a new file, or `.build` is deleted, and a second run is started
- **THEN** the second one waits until the first has ended

## MODIFIED Requirements

### Requirement: A release is built from its tag alone

`scripts/release.sh` SHALL compile the release in a fresh clone of the release tag at `.build/release-checkout/src` and SHALL NOT compile in the checkout it is run from. It SHALL read all of itself before it does anything, so that writing the script again while it runs changes no later step. It says on standard output what it is doing, one line for each step that takes time. It SHALL act on the repository of the current directory: the variables that `git rev-parse --local-env-vars` names (`GIT_DIR`, `GIT_INDEX_FILE` and the like) and `CDPATH` SHALL be ignored when a caller sets them. It SHALL refuse to start when that folder already exists, and SHALL delete the folder it made, at the latest when it ends, also when it is interrupted while it makes the folder, or once more while it deletes it, except when it is killed by a signal no trap sees. The commit is the one `HEAD` names when the script starts, and the clone SHALL be put on that commit, whatever branches carry the tag's name. What the script takes from the checkout (`Package.resolved`, the entitlements) it SHALL take before the build, and the `Package.resolved` it ships SHALL be that copy, with the hash that was taken then; one that is another by the end of the build SHALL be refused before anything is signed. Once the signature of the binary is checked, and before anything is sent to Apple, the script SHALL delete the folder of the clone and not come back to it: cleaning `.build` while Apple looks at the binary SHALL NOT keep the result from being delivered, and a folder that another release makes there meanwhile SHALL NOT be deleted. When something the release needs cannot be read or checked, or is no longer what it was at the start, the script SHALL stop. After the build and before anything is signed it SHALL refuse when the tag no longer names the commit `HEAD` was at when the run started, when the clone is at another commit, or when `git status` in the clone reports a change; it SHALL look at the tag again before it submits to Apple and once Apple has accepted. The clone and every later git command SHALL ignore the git configuration and attributes of the user and of the system, whose filters could change the files on checkout without `git status` reporting it.

Dependencies SHALL be built at the versions of the `Package.resolved` of the checkout, with SwiftPM forbidden to resolve others and with an empty SwiftPM configuration folder. A tag that tracks `.swiftpm/configuration`, as a folder or as a link, SHALL be refused, because it can redirect a dependency, and so SHALL a tag that tracks a symbolic link anywhere but under `channel/`, which is no part of the build, because the build would read or run whatever the link leads to. `SWIFT_EXEC` and `SWIFT_EXEC_MANIFEST` SHALL NOT reach the build, so the compiler is the one `PROVENANCE` names, and neither SHALL `SWIFTPM_BUILD_DIR` and `SWIFTPM_MIRROR_CONFIG`, which name other folders. Without that file the script SHALL refuse before the build. The file is not tracked, so the tag alone does not determine the versions.

The script SHALL stop before it signs when an input or a tool is not the one it checked: a signature guard older than its sources, entitlements that changed while the run started, or a `Package.resolved` that the build changed. The signature guard it runs SHALL be a copy it took before the build, and its age SHALL be that of the copy. A cdhash SHALL be recorded only when `codesign` succeeded and showed 40 hexadecimal digits.

The output directory SHALL hold that `Package.resolved` and a file `PROVENANCE` with the lines `tag`, `commit`, `swift`, `macos-sdk`, `package-resolved-sha256`, `cdhash-arm64`, `cdhash-x86_64` and `sha256`. The Swift and SDK versions SHALL be those the tools report in the clone right before the build; when they report others right after it, the script SHALL stop before it signs. The binary SHALL NOT have the name of another file of the output, the output directory SHALL NOT be `.build` nor lie inside it, where the clone is and which a clean build deletes, also when its path is spelled in other letters that the file system takes for the same, and `DIST_DIR` SHALL NOT go up (`..`) after it has gone down into a folder. When `NOTARIZE=1` and a rehearsal of the same tag is there, the script SHALL compare the two before it submits, `sha256` left out, print a warning with the differing lines when they differ, and say on standard output that they are the same when they are; when there is no `PROVENANCE` of a rehearsal, or it cannot be read, or it or its folder is a symbolic link, it SHALL say that there is no record of one. None of the three SHALL stop the run. The commands it prints at the end SHALL push the tag by its full name (`refs/tags/<tag>`) and name the repository that `git push` resolves `origin` to with the user's own git configuration, also in the command that asks the remote for the tag; when that is no repository on the host github.com, that command names `origin`.

#### Scenario: The live checkout changes while the release is built

- **WHEN** another session commits, switches the branch and edits a tracked file in the checkout during the build
- **THEN** the run succeeds, the compiled files are those of the tag, and `PROVENANCE` names the tag's commit

##### Example: a commit during the build

- **GIVEN** tag `v1.2.3` on a commit where `other.txt` holds `a`
- **WHEN** `other.txt` is changed and committed in the checkout while the build runs
- **THEN** the build saw `other.txt` with `a`, and `.build/release-checkout` is gone afterwards

##### Example: the script itself

- **GIVEN** a release build of tag `v1.2.3` with `NOTARIZE=1`
- **WHEN** `scripts/release.sh` is written again in place during the build, with another line for the signing step, or without its first lines
- **THEN** the run ends as it would have, with the steps of the script it was started with

#### Scenario: The tag moves while the release is built

- **WHEN** the release tag is moved to another commit during the build
- **THEN** the script fails, nothing is signed, and the output directory is not left behind

##### Example: a moved tag

- **GIVEN** a release build of tag `v1.2.3`
- **WHEN** `git tag -f v1.2.3` moves the tag to a new commit during the build
- **THEN** the message says that `v1.2.3 no longer points at` the commit that was built

#### Scenario: The build folder is cleaned while Apple looks at the release

- **WHEN** `.build` is deleted after the binary was submitted to Apple
- **THEN** the run ends as it would have, and the output directory is complete

##### Example: make clean

- **GIVEN** a release build of tag `v1.2.3` with `NOTARIZE=1`
- **WHEN** `make clean` runs in the checkout while `notarytool` waits, and Apple accepts
- **THEN** the exit code is 0 and `dist/v1.2.3/Package.resolved` is the file of the start

##### Example: another release meanwhile

- **GIVEN** a real run of `v1.2.3` whose binary Apple looks at
- **WHEN** `.build` is deleted and another release makes `.build/release-checkout`
- **THEN** the first run delivers its result, and the folder of the other one is still there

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

#### Scenario: A branch carries the name of the tag

- **WHEN** a branch with the tag's name points at another commit
- **THEN** the release is built from the commit of the tag

##### Example: a branch elsewhere

- **GIVEN** tag `v1.2.3` on a commit where `other.txt` holds `a`, and branch `v1.2.3` on a commit where it holds `b`
- **WHEN** `scripts/release.sh` runs on the tag
- **THEN** the build saw `other.txt` with `a`, and the exit code is 0
