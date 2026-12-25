# tab-ownership-marker Specification

## Purpose

TBD - created by archiving change 'tab-ownership-marker'. Update Purpose after archive.

## Requirements

### Requirement: Marker is opt-in via `--mark-tab` flag, default OFF

The CLI SHALL NOT mutate any Safari tab title unless the caller explicitly opts in via the `--mark-tab` flag, the `SAFARI_BROWSER_MARK_TAB=1` environment variable, or one of the dedicated `safari-browser tab unmark` / `tab is-marked` subcommands. Default behavior across every existing subcommand SHALL remain byte-identical to pre-change behavior — no observable title mutation.

#### Scenario: default invocation does not mutate title

- **WHEN** a user runs `safari-browser click button.upload --url plaud` with no `--mark-tab` flag
- **AND** the env variable `SAFARI_BROWSER_MARK_TAB` is unset or `0`
- **THEN** the target tab's title before and after the operation SHALL be byte-identical
- **AND** no AppleScript `set name of tab` SHALL be issued

#### Scenario: --mark-tab flag opts into title mutation

- **WHEN** a user runs `safari-browser click button.upload --url plaud --mark-tab`
- **THEN** the tab title SHALL be wrapped with the marker before the click runs
- **AND** SHALL be unwrapped after the click completes (per Requirement: Ephemeral marker default)

#### Scenario: env var equivalent to flag

- **WHEN** a user sets `SAFARI_BROWSER_MARK_TAB=1` and runs any command without explicit `--mark-tab`
- **THEN** the command SHALL behave as if `--mark-tab` was passed


<!-- @trace
source: tab-ownership-marker
updated: 2026-04-25
code:
-->

---
### Requirement: Marker content is hardcoded, no caller input

The marker SHALL consist of exactly two zero-width-space code points (`U+200B`) — one prefix, one suffix — bracketing the original tab title. The marker content SHALL NOT be configurable via flag, env variable, config file, or any other runtime input. The implementation SHALL define the marker as a single Swift constant in `Sources/SafariBrowser/Marker/MarkerConstants.swift` and reference it from every wrap / unwrap / detection site.

#### Scenario: marker constant is the same everywhere

- **WHEN** any code path constructs, detects, or removes a marker
- **THEN** it SHALL reference the constant from `MarkerConstants` (e.g., `MarkerConstants.prefix`, `MarkerConstants.suffix`)
- **AND** SHALL NOT use a literal `\u{200B}` or any other zero-width character inline

#### Scenario: no flag accepts caller-supplied marker content

- **WHEN** a future contributor proposes a `--mark-tab "[my-agent]"` API or any variant accepting caller content
- **THEN** the proposal SHALL be rejected without a corresponding spec amendment to this requirement
- **AND** any code path that reads marker content from caller input SHALL fail spec review


<!-- @trace
source: tab-ownership-marker
updated: 2026-04-25
code:
-->

---
### Requirement: Ephemeral marker default

When `--mark-tab` is opted in (without `--mark-tab-persist`), the system SHALL apply the marker to the target tab's title before the operation begins and SHALL remove the marker after the operation completes (success, failure, or partial failure). This holds too when the error says that no tab is in front any more: another window can have come to the front, so the marked tab is looked for in the window where it was marked, by the id of that window, and the tabs of no other window are read for it. Only when that id could not be read was the marked tab simply the one in front; then Safari is not asked again (document-targeting, "No tab in front"), and the line of Requirement: Best-effort title-restore on race is written. The two flags SHALL be mutually exclusive: `--mark-tab` selects ephemeral mode (the default opt-in), `--mark-tab-persist` selects persist mode. In persist mode, the marker SHALL remain on the title after the invocation exits and SHALL be removed only by an explicit `safari-browser tab unmark` invocation or by Safari closing the tab.

#### Scenario: ephemeral mode wraps then restores

- **WHEN** `--mark-tab` is invoked (ephemeral implicit)
- **AND** the operation succeeds
- **THEN** the title SHALL be byte-identical before and after the invocation

#### Scenario: ephemeral cleanup runs even on operation failure

- **WHEN** `--mark-tab` is invoked
- **AND** the operation throws (e.g., `elementNotFound`)
- **THEN** the marker SHALL still be removed before the CLI exits, when the marked tab shows the page that was marked and is found as Requirement: The marker stays with one tab says, which is not so when it was moved to another window
- **AND** otherwise one line SHALL say that the title was not restored, and no other title is touched
- **AND** the original error SHALL still be surfaced to the caller

##### Example: the marked tab is gone

- **GIVEN** `click a --mark-tab` without a target, and a front window whose tab goes away after it was marked
- **WHEN** the click finds no tab in front
- **THEN** the error says that the front window has no tab, one line says that the title was not restored, and the tabs of other windows are not read
- **AND** the same holds when that window was closed and no other is there; the error then says that Safari has no window

##### Example: another window comes to the front

- **GIVEN** `click a --mark-tab` without a target, and a window without a tab that comes to the front after the title was marked
- **WHEN** the click finds no tab in front
- **THEN** the error says that the front window has no tab, and the marked tab has its title back

##### Example: the window has no id

- **GIVEN** `click a --mark-tab` without a target, the id of the front window cannot be read, and the tab goes away after it was marked
- **WHEN** the click finds no tab in front
- **THEN** no script is sent after that is known, and one line says that the title was not restored

#### Scenario: persist mode survives invocation boundary

- **WHEN** `safari-browser click button --url plaud --mark-tab persist` runs and exits 0
- **THEN** the tab title SHALL still contain the marker after exit
- **AND** a subsequent `safari-browser tab is-marked --url plaud` SHALL exit 0

#### Scenario: tab unmark removes a stuck marker

- **WHEN** a previous `--mark-tab-persist` invocation crashed before its restore step ran
- **AND** the user runs `safari-browser tab unmark --url plaud`
- **THEN** the marker SHALL be removed from the title
- **AND** the command SHALL exit 0

---
### Requirement: Best-effort title-restore on race

If the target tab's title changes during the operation in a way that prevents safe unwrap (page navigation, JS rewriting `document.title`, Safari rebranding), cleanup SHALL detect the divergence by comparing the expected title with the current one, in the same step in the page that would restore it. A tab that is not found any more, or does not answer, counts as such a change. On detection, cleanup SHALL emit a single warning to stderr — `[mark-tab: title changed during operation; original not restored]` — and exit without further title mutation. Cleanup SHALL NOT attempt to force the original title back, retry, or enter a polling loop; it looks once in each of the places that Requirement: The marker stays with one tab names. The warning SHALL reach the caller also when a daemon runs the command, and cleanup SHALL NOT make a command fail whose operation went well.

#### Scenario: navigation mid-operation triggers warning

- **WHEN** `--mark-tab` is invoked against a tab
- **AND** during the operation Safari navigates to a different URL (changing `document.title` as a side effect)
- **THEN** cleanup SHALL emit exactly one stderr line containing `mark-tab: title changed during operation`
- **AND** SHALL NOT issue any further `set name of tab` calls
- **AND** the CLI exit code SHALL reflect the original operation's outcome (success or failure), not the cleanup's race

#### Scenario: idempotent unwrap when title still matches

- **WHEN** the title at cleanup time still contains the marker pair around the same original content
- **THEN** unwrap SHALL succeed
- **AND** SHALL NOT emit a warning

---
### Requirement: `tab is-marked` query subcommand

The CLI SHALL expose `safari-browser tab is-marked` accepting standard `TargetOptions` and emitting no stdout output. Exit code SHALL be `0` when the resolved target tab's title currently contains the marker pair, `1` when it does not, and `2` on any other error (target not found, AppleScript failure, etc.). This is the **only** machine-readable ownership probe; no JSON output, no side effects, no marker mutation.

#### Scenario: marked tab returns exit 0

- **WHEN** a tab's title is currently wrapped by the marker
- **AND** the user runs `safari-browser tab is-marked --url plaud`
- **THEN** the command SHALL exit 0
- **AND** SHALL emit nothing on stdout

#### Scenario: unmarked tab returns exit 1

- **WHEN** a tab's title does not contain the marker
- **AND** the user runs `safari-browser tab is-marked --url plaud`
- **THEN** the command SHALL exit 1
- **AND** SHALL emit nothing on stdout

#### Scenario: target resolution failure returns exit 2

- **WHEN** `safari-browser tab is-marked --url no-such-pattern` runs
- **AND** no Safari tab matches
- **THEN** the command SHALL exit 2
- **AND** SHALL emit a `documentNotFound` error on stderr (standard error shape)


<!-- @trace
source: tab-ownership-marker
updated: 2026-04-25
code:
-->

---
### Requirement: Daemon-spanning marker for multi-step requests

When a request is routed through `persistent-daemon` and the request carries `markTab: true`, the daemon SHALL own the wrap-and-unwrap pair across the entire request lifetime — including all internal AppleScript calls that a single command issues (e.g., `js --large` chunked reads). The marker SHALL NOT be wrapped per AppleScript call; it SHALL be wrapped once at request start and unwrapped once at request end (or on the request actor's error path).

#### Scenario: daemon marker spans chunked-read sequence

- **WHEN** an exec script issues a `js` step that triggers chunked-read (`doJavaScriptLarge`) under `--mark-tab`
- **AND** the daemon is opt-in active
- **THEN** the marker SHALL be applied exactly once before the first AppleScript call
- **AND** SHALL be removed exactly once after the last AppleScript call
- **AND** SHALL NOT toggle on every internal chunk read

The title read that wrap, unwrap, `tab is-marked` and `tab unmark` compare SHALL reach them unchanged on both transports (#329): the daemon trims whitespace from both ends of an answer, and that whitespace includes the marker code point (`U+200B`), so the read SHALL be framed so that neither end of the title is an end of the answer.

#### Scenario: daemon-routed exec --mark-tab restores the title

- **WHEN** `safari-browser exec --script s.json --url test-page.html --mark-tab` is routed through the daemon
- **THEN** the title after the command SHALL be byte-identical to the title before it


<!-- @trace
source: tab-ownership-marker
updated: 2026-04-25
code:
-->

---
### Requirement: Non-interference classification

The `--mark-tab` opt-in operation is classified as **passively interfering** per `non-interference` capability semantics: it mutates target-tab user-visible state (even if the visible diff is zero-width). The default OFF behavior SHALL remain **non-interfering**. Documentation in `non-interference/spec.md` SHALL be updated to reference this requirement and add `--mark-tab` to the explicit opt-in list alongside `--allow-hid` and `--native`.

#### Scenario: opt-in mutation is logged, default is silent

- **WHEN** any subcommand runs without `--mark-tab` and without `SAFARI_BROWSER_MARK_TAB=1`
- **THEN** no AppleScript `set name of tab` SHALL appear in the daemon log or any stderr trace

#### Scenario: opt-in mutation appears in daemon log

- **WHEN** a daemon-routed request carries `markTab: true`
- **AND** daemon logging is at default verbosity
- **THEN** the daemon log SHALL include a line indicating marker wrap and unwrap timestamps for the request

<!-- @trace
source: tab-ownership-marker
updated: 2026-04-25
code:
-->

---
### Requirement: The marker stays with one tab

The title SHALL be read and marked in one step in the page, so that what is written comes from the page it is written to, and a title that has the marker already is left as it is. In ephemeral mode the page SHALL keep, under a name that no other command has, the title it had and the marked one; no title SHALL be sent to be compared or written, because `osascript` takes composed characters apart. The marker SHALL be taken off the tab it was put on, which is the one whose page has that name: neither its place, nor its address, nor an equal title tells it. It is looked for at the place where it was marked, whatever address that shows, and then among the tabs of the same window that show the address it had when it was marked or one that the URL flag matches, because it can have moved. A tab that no URL flag named is the one that was the current tab of its window, or had the given number, when it was marked, also when another one is the current tab afterwards. The title SHALL be written only when it is exactly the marked one, in the same step as that check, and the name SHALL be taken away in that step too. A page that does not answer SHALL NOT be asked again. No other tab SHALL get a title or a marker. A tab that moved to another window, or that moved and shows an address that is neither of these, is not found: it keeps the marker, and the line says so. The same holds for `--window <n>` when the id of the window cannot be read, and for a target with `--profile` alone, when another tab is the current one afterwards. The operation itself resolves the target for itself, as it does without a marker.

#### Scenario: The tab leaves the pattern while it is marked

- **WHEN** `--mark-tab` or `--mark-tab-persist` is used with a URL flag, the tab leaves the pattern during the command, and another tab matches it
- **THEN** no title of another tab changes
- **AND** the outcome of the command is that of the operation

##### Example: no other tab gets the title

- **GIVEN** tabs with the titles `One` and `Two` that both match `a.example`, and `click a --url a.example --first-match --mark-tab`
- **WHEN** the first tab goes to another page after any of the steps
- **THEN** the second title is `Two`, and the command ends well

##### Example: the marker is taken off where it was put

| During the click | The titles afterwards |
| ---------------- | --------------------- |
| the address of the marked tab changes, its title does not | as before the command |
| a tab before it closes | as before the command |
| a tab before it closes, and another one that matches comes to its place | as before the command |
| a tab before it closes, and it shows another address that the pattern matches | as before the command |
| it goes to another page, and no other tab matches | that of the new page, and one line on stderr says that the title was not restored |

##### Example: it is told by what was left in it

- **GIVEN** a tab with the title `Dash`, and another tab of the window that matches as well and has the title `Dash` with a marker of its own
- **WHEN** the first is marked, and its address changes to one that does not match, but not its title
- **THEN** the first title is `Dash`, the second has its marker, and nothing is said
- **AND** a title that had a marker before the command has it afterwards, and no name is left in any page

##### Example: a title with accents

- **GIVEN** the titles `Café`, `データ` and `한글`, each character composed, and scripts that arrive with their characters taken apart
- **WHEN** `click a --url a.example --mark-tab` runs
- **THEN** each title is the same afterwards, code point by code point, and nothing is said

##### Example: a tab that is not named by its address

- **GIVEN** `click a --mark-tab` with `--window-id 7`, or without a target, and a link that opens in another tab
- **WHEN** the new tab is the current one after the click
- **THEN** the marker is taken off the first tab, and the new one is not asked

##### Example: a page that does not answer

- **GIVEN** a page that does not answer any more after the click
- **WHEN** the marker is to be taken off
- **THEN** it is asked once, no other tab is asked, and one line says that the title was not restored
