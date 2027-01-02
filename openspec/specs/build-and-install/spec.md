# build-and-install Specification

## Purpose

定義專案的建置、安裝與清理入口，包含預設 ad-hoc 開發安裝、可供完全取用磁碟（FDA）授權跨重編保留的 Developer ID 安裝，以及簽章驗證與原子替換的失敗邊界。

## Requirements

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

---
### Requirement: Install via Makefile

系統 SHALL 提供 `make install`，建置 release binary 後以 ad-hoc 簽章安裝至 `$(INSTALL_DIR)/safari-browser`；`INSTALL_DIR` 預設為 `~/bin`。此預設 SHALL 不要求 `DEVELOPER_ID`，讓沒有 Apple Developer 憑證的使用者仍能安裝。

安裝 SHALL 在目的目錄建立暫存檔，複製 binary、設定執行權限並完成簽章，再以同一檔案系統的 rename 原子替換正式路徑，SHALL NOT 直接覆寫舊 inode。簽章失敗時 SHALL 保留既有安裝並清理暫存檔。安裝後 SHALL 核對正式路徑與本次暫存成品的 SHA-256；若另一個安裝已替換該路徑，SHALL 回報失敗且不刪除或還原他人的安裝。

#### Scenario: Install the binary

- **WHEN** 使用者執行 `make install`
- **THEN** 建置完成的 binary 以 ad-hoc 簽章及執行權限原子安裝至目的路徑
- **AND** 指引說明 ad-hoc FDA 授權不能保證跨重編保留，並指向 `DEVELOPER_ID=<cert-sha1> make install-signed`

#### Scenario: Replace a binary still held by a running process

- **GIVEN** 舊 binary 的 inode 仍由執行中的程序持有
- **WHEN** 安裝成功替換正式路徑
- **THEN** 正式路徑指向新 inode，新 binary 可啟動，舊程序仍持有原本的檔案

#### Scenario: Signing fails before replacement

- **GIVEN** 目的路徑已有可用 binary
- **WHEN** 暫存成品無法完成簽章
- **THEN** 安裝以非零狀態結束，既有 binary 保持原樣且暫存檔被清理

#### Scenario: Another installer replaces the destination

- **WHEN** rename 後正式路徑的 SHA-256 與本次暫存成品不同
- **THEN** 安裝以非零狀態回報競爭，不宣稱本次成品已安裝，也不還原或刪除正式路徑

<!-- @trace
source: repo-setup-and-plugin
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
-->

<!-- @trace
source: shared-install-signature-contract
code:
  - Makefile
  - Sources/SafariBrowser/Info.plist
  - Sources/SafariBrowser/Entitlements.plist
  - scripts/verify-install-signature.swift
-->

---
### Requirement: Install with a durable Developer ID signature

系統 SHALL 提供獨立的 `make install-signed`，供需要 `history`、`bookmarks`、`cloud-tabs`、`downloads` 等 FDA 查詢，且具備 Developer ID 簽署憑證的使用者選用。此 target SHALL 要求非空的 `DEVELOPER_ID`，以該憑證、hardened runtime 與 `Sources/SafariBrowser/Entitlements.plist` 簽署暫存成品，並使用與 `install` 相同的目的路徑及原子替換方式。本機自行建置安裝 SHALL 不要求 notarization 或 `NOTARY_PROFILE`。

簽章 identifier SHALL 來自 `Sources/SafariBrowser/Info.plist` 的 `CFBundleIdentifier`（由 `Package.swift` 嵌入 binary），SHALL NOT 由暫存檔名或另一份硬編碼 identifier 決定。產出的 designated requirement（DR）SHALL 採 Developer ID identity-bound 形狀：identifier、Apple generic anchor、Developer ID 憑證條件與 leaf certificate 的 team OU，而非內容雜湊。跨重編保留既有 FDA 授權 SHALL 以維持同一簽署身分與 DR 為前提；更換身分或 `CFBundleIdentifier` SHALL 不被描述為保證保留授權。

在替換正式路徑前，簽章 guard SHALL 確認程式簽章有效、binary 滿足其自身 DR、DR 為 Developer ID 形狀，且 `com.apple.security.automation.apple-events` entitlement 為布林真值。簽署或此驗證失敗 SHALL 保留既有安裝並清理暫存檔。rename 後 SHALL 再對正式路徑執行相同驗證，並核對 SHA-256 為本次成品；任一條件不成立 SHALL 回報非零狀態，不自動還原或刪除可能由其他安裝寫入的 binary。

#### Scenario: Install a signed build for local data access

- **GIVEN** `DEVELOPER_ID` 指定可用的 Developer ID 簽署憑證
- **WHEN** 使用者執行 `make install-signed`
- **THEN** 通過簽章 guard 的暫存成品才會替換正式路徑，且正式路徑再次通過相同 guard 與本次成品雜湊核對後才回報成功
- **AND** 使用者被指引手動將安裝的 binary 加入系統設定的 FDA；簽章驗證不等於已取得 FDA 授權

#### Scenario: Missing signing identity

- **WHEN** 使用者未設定 `DEVELOPER_ID` 而執行 `make install-signed`
- **THEN** 安裝以非零狀態結束且不替換正式路徑

#### Scenario: Reject a signed build outside the contract

- **WHEN** 暫存成品的簽章失效、不滿足自身 DR、非 Developer ID DR 形狀或缺少布林真值的 Apple Events entitlement
- **THEN** guard 拒絕安裝，既有 binary 保持原樣

#### Scenario: Validate an existing installation without modifying it

- **WHEN** 使用者執行 `make verify-install-signature`
- **THEN** guard 唯讀檢查已安裝 binary 是否具有可辨識且滿足的 identity-bound DR 與有效程式簽章，不要求憑證、FDA 授權或 Safari 執行中
- **AND** 無法確認 durability 時回報非零狀態；細分退出碼以 `scripts/verify-install-signature.swift` 標頭為準，make 包裝層不保證保留該退出碼

<!-- @trace
source: shared-install-signature-contract
code:
  - Makefile
  - Package.swift
  - Sources/SafariBrowser/Info.plist
  - Sources/SafariBrowser/Entitlements.plist
  - scripts/verify-install-signature.swift
-->


---
### Requirement: Clean via Makefile

The system SHALL provide a Makefile with `clean` target that removes the `.build/` directory.

#### Scenario: Clean build artifacts

- **WHEN** user runs `make clean` in the repo root
- **THEN** the `.build/` directory is removed


<!-- @trace
source: repo-setup-and-plugin
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
-->

---
### Requirement: Git repository initialized

The system SHALL have a git repository with proper `.gitignore` excluding `.build/`, `.swiftpm/`, `Package.resolved`, and `references/`.

#### Scenario: Gitignore covers build artifacts

- **WHEN** user runs `git status` after a build
- **THEN** `.build/`, `.swiftpm/`, and `Package.resolved` are not shown as untracked files

<!-- @trace
source: repo-setup-and-plugin
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
-->

---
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

---
### Requirement: The strict build lists every warning

`make test-strict-build` SHALL compile Sources and the tests with warnings as errors, and SHALL fail when there is a warning, also one of the package manager, of `Package.swift` or of the linker. A strict build stops at the first module that has one, so on failure `scripts/strict-build.sh` SHALL build the package again from nothing without the flag, and print the output of the strict build, then the warnings of the second build, and their number. When the second build fails as well, its whole output SHALL be printed first, and the script SHALL say that warnings can be missing from the list.

A warning is a line that says so first, after the place in the code or the name of the program it comes from. An error or a note that quotes one is none, and neither is a line of quoted source, which ends the warning it stands behind. A warning is listed with the lines that belong to it: those that are indented, such as the file names of the package manager, and the one that says where a macro is used when the warning is in the macro. The same warning with the same lines is listed once, and the number counts each warning once, however many lines it has. Output that cannot be read SHALL end the run as a failure of its own (status 2), not count as no warnings.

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

---
### Requirement: A release carries the version of its tag

`scripts/release.sh` SHALL stop before the build when `CFBundleVersion` in `Sources/SafariBrowser/Info.plist` is not the release tag without its leading `v`, byte for byte, a prerelease part included, or is not a string. The file it reads SHALL be the one of the tag, in the clone that is built, not the one of the checkout. The message SHALL name the file, the value it holds, or the type of that value when it is not a string, or that it holds none, and the value the tag needs. A newline at the end and a control character SHALL be visible in the message. The linker embeds that file in the binary, so a value nobody changed would ship the version of an earlier release without an error.

#### Scenario: The version was not changed

- **WHEN** the tag's `Info.plist` holds another `CFBundleVersion` than the tag, one that is not a string, or none
- **THEN** the script fails before the build and leaves no output directory

##### Example: an earlier version

- **GIVEN** tag `v1.2.3` on a commit whose `Info.plist` holds `CFBundleVersion` `1.2.2`
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero, `swift build` was not called, and the message holds `Sources/SafariBrowser/Info.plist`, `1.2.2` and `1.2.3`

##### Example: no version at all

- **GIVEN** tag `v1.2.3` on a commit whose `Info.plist` has no `CFBundleVersion`
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero, `swift build` was not called, and the message says that `CFBundleVersion` is missing

##### Example: a newline at the end

- **GIVEN** tag `v1.2.3` on a commit whose `Info.plist` holds `1.2.3` followed by a newline
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero, `swift build` was not called, and the message holds `1.2.3$`

##### Example: a NUL character

- **GIVEN** tag `v1.2.3` on a commit whose `Info.plist` holds `1.2.3` followed by a NUL character
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero, `swift build` was not called, and the message holds `1.2.3^@`

##### Example: not a string

- **GIVEN** tag `v1.2.3` on a commit whose `Info.plist` holds a dictionary with the one key `1.2.3` as `CFBundleVersion`
- **WHEN** `scripts/release.sh` runs
- **THEN** it exits non-zero, `swift build` was not called, and the message says that the value is of type dictionary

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
