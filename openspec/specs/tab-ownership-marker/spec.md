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

When `--mark-tab` is opted in (without `--mark-tab-persist`), the system SHALL apply the marker to the target tab's title before the operation begins and SHALL remove the marker after the operation completes (success, failure, or partial failure). In both modes the target SHALL be settled on one tab before anything is written: the tab that the URL flag names, the tab with the given number, or the current tab of its window, by the id of that window and the number of the tab (#534, #555). With `--profile` that window is one of the profile. The current tab of a window SHALL be marked only while it is the current one, which is checked just before the mark; when it is not any more, or has gone, the command SHALL fail with an error that names the target it was given, and nothing is marked. What comes to the front after that changes nothing: neither for the mark, nor for the click, nor for the title that is put back, and the tabs of no other window are read for them. When Safari does not say that id, or which tab is the current one, nothing SHALL be marked: at the next step another tab could be at that position. That is so for a command without a target, for `--window <n>` whose id could not be read when the command started (document-targeting), and for every other target when the windows are listed without an id. `click` SHALL then fail with an error that says so, and nothing is clicked; the steps of `exec` run all the same, and one line says that the title was not marked. A target that is not there has the error that it has without a marker. The two flags SHALL be mutually exclusive: `--mark-tab` selects ephemeral mode (the default opt-in), `--mark-tab-persist` selects persist mode. In persist mode, the marker SHALL remain on the title after the invocation exits and SHALL be removed only by an explicit `safari-browser tab unmark` invocation or by Safari closing the tab.

#### Scenario: ephemeral mode wraps then restores

- **WHEN** `--mark-tab` is invoked (ephemeral implicit)
- **AND** the operation succeeds
- **THEN** the title SHALL be byte-identical before and after the invocation, unless the page changed it meanwhile (Requirement: Best-effort title-restore on race)

#### Scenario: ephemeral cleanup runs even on operation failure

- **WHEN** `--mark-tab` is invoked
- **AND** the operation throws (e.g., `elementNotFound`)
- **THEN** cleanup SHALL still run before the CLI exits. When it takes the marker off, and when it leaves the title and writes one line instead, is what Requirement: The marker stays with one tab and Requirement: Best-effort title-restore on race say, as after an operation that went well
- **AND** the original error SHALL still be surfaced to the caller

##### Example: the tab is gone before it is marked

- **GIVEN** `click a` with `--mark-tab` or `--mark-tab-persist` and without a target, and a front window whose tab goes away, or whose current tab becomes another one, once it was read which one it is
- **WHEN** the title is to be marked
- **THEN** the error names the current tab of the front window, no title is changed, nothing is clicked, and the tabs of other windows are not read

##### Example: another window comes to the front

- **GIVEN** `click a --mark-tab` without a target, and a window without a tab that comes to the front once it was read which tab is in front
- **WHEN** the command goes on
- **THEN** the tab that was in front is marked and clicked, and has its title back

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

##### Example: the click closes the tab

- **GIVEN** a button that closes its tab, the only one, and `click` with `--mark-tab`, with or without a target
- **WHEN** it was clicked
- **THEN** the command ends well, and the line is written once
- **AND** when a step of the daemon's `exec --mark-tab` closed the tab, the results of the steps are there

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

The marker is put on, looked for and taken off inside the page (Requirement: The marker stays with one tab), so for that no title comes back. Only `tab is-marked` reads one, and it SHALL reach it unchanged on both transports (#329): the daemon trims whitespace from both ends of an answer, and that whitespace includes the marker code point (`U+200B`), so the read SHALL be framed so that neither end of the title is an end of the answer. The steps of a script resolve their targets for themselves, as they do without a marker.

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

The title SHALL be read and marked in one step in the page, so that what is written comes from the page it is written to, and a title that has the marker already is left as it is. In ephemeral mode the page SHALL keep, under a name that no other command has, the title it had and the marked one; no title SHALL be sent to be compared or written, because `osascript` takes composed characters apart. The marker SHALL be taken off the tab it was put on, which is the one whose page has that name: neither its place, nor its address, nor an equal title tells it. It is looked for at the place where it was marked, whatever address that shows, and then among the tabs of the same window that show the address it had when it was marked or one that the URL flag matches, because it can have moved. A tab that no URL flag named is the one that was the current tab of its window, or had the given number, when it was marked, also when another one is the current tab afterwards, and also with `--profile` alone (#534). The title SHALL be written only when it is exactly the marked one, in the same step as that check, and the name SHALL be taken away in that step too. A page that does not answer SHALL NOT be asked again. No other tab SHALL get a title or a marker. A tab that moved to another window, or that moved and shows an address that is neither of these, is not found: it keeps the marker, and the line says so.

#### Scenario: The tab leaves the pattern while it is marked

- **WHEN** `--mark-tab` or `--mark-tab-persist` is used with a URL flag, the tab leaves the pattern during the command, and another tab matches it
- **THEN** no title of another tab changes
- **AND** the outcome of the command is that of the operation, which does not happen when the tab leaves the pattern before it (Requirement: The click goes to the marked tab)

##### Example: no other tab gets the title

- **GIVEN** tabs with the titles `One` and `Two` that both match `a.example`, and `click a --url a.example --first-match --mark-tab`
- **WHEN** the first tab goes to another page after any of the steps
- **THEN** the second title is `Two`, and the command ends well when the click was before that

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

- **GIVEN** `click a --mark-tab` with `--window-id 7`, without a target, or with `--profile Work` alone while a window of another profile is in front, and a link that opens in another tab
- **WHEN** the new tab is the current one after the click
- **THEN** the marker is taken off the first tab, and the new one is not asked, nor is the window of the other profile

##### Example: a page that does not answer

- **GIVEN** a page that does not answer any more after the click
- **WHEN** the marker is to be taken off
- **THEN** it is asked once, no other tab is asked, and one line says that the title was not restored

---
### Requirement: The click goes to the marked tab

With `--mark-tab` or `--mark-tab-persist`, `click` SHALL click in the tab that was marked, or nowhere (#545). The page SHALL be known by what the mark left in it, which is checked in the same step in the page as the click. The tab is looked for at the place where it was marked, and then among the tabs of the same window that the URL flag matches or, when none was given, that show the address it had when it was marked. With a URL flag its address SHALL still match, as without a marker. When it is not found, has left the pattern, or shows another page, also one with the same address, the command SHALL fail with an error which says that the marked tab was not found again and that no other tab was clicked. A click that closes its tab can be answered by Safari with "no such tab", which looks the same; so the error SHALL say too that the marked tab can have been clicked, when the click closed it or took it away (#570). A tab whose window Safari gives no id for, or that a list without ids names, is not marked (Requirement: Ephemeral marker default), and so not clicked.

An answer of nothing SHALL NOT count as a click: a tab that is still loading runs no script. When the tab gives no answer to the mark itself, nothing is marked, and the command SHALL fail with an error that says so. The search goes on after such a tab, and when the marked one is not found, the error SHALL say that a tab gave no answer and that it is not known whether the element was clicked. What the page throws, for a selector that is not valid for one, SHALL be the error of the command.

The target SHALL be looked up once for the mark and the click together, so the warning of `--first-match` is written once. Only when the tab leaves the pattern, or moves within its window, between the look and the mark is it looked up once more, as for any command, and the warning is written again when several still match; the tab that is found then is the marked one. With `--mark-tab-persist` a click that goes to the marked tab SHALL take away what the mark left in the page; when it goes nowhere, that stays until the page is left, or until a later call that makes a slot removes it (unused for ten minutes).

A step of `exec` that clicks resolves its target for itself.

#### Scenario: where the click goes

- **WHEN** `click` runs with `--mark-tab` or `--mark-tab-persist`, and the tabs change between the mark and the click
- **THEN** the marked tab is clicked once, or nothing is

##### Example: where the click goes

A window with the tabs `X` at `x.example`, `One` at `a.example/1`, the current one, and `Two` at `a.example/2`, and `click a` with `--url a.example --first-match`, with a number of the tab (`--window-id 7 --tab-in-window 2`, `--window 1 --tab-in-window 2` or `--document 2`), with `--window-id 7`, or without a target:

| Between the mark and the click | The target | What is clicked |
| ------------------------------ | ---------- | --------------- |
| `X` closes | the URL or the number | `One` |
| `One` changes its address to `a.example/other` | the URL | `One` |
| `Two` becomes the current tab | `--window-id 7`, or none | `One` |
| `One` leaves the pattern | the URL | nothing, and the command fails |
| `X` closes, and `One` changes its address to `a.example/other` | the number | nothing, and the command fails; `One` keeps the marker |
| `One` closes | any with a window or a URL | nothing, and the command fails |
| `One` closes, the only tab of the only window | `--window-id 7`, or none | nothing, and the command fails; no other window is read |
| `One` loads its page anew | the URL | nothing, and the command fails; the error says that the page may have been loaded anew |

##### Example: a tab that gives no answer

- **GIVEN** the same tabs and targets
- **WHEN** `One` begins to load a page after the mark and runs no script yet
- **THEN** nothing is clicked, and the command fails with an error that says that a tab gave no answer
- **AND** when `X` closes instead, and `Two`, which comes to the place of `One`, is still loading, `One` is clicked

##### Example: a tab that is still loading when it is to be marked

- **WHEN** `One` is still loading when `click` with a marker is to mark it
- **THEN** nothing is clicked, no title is changed, and the error says that the tab gave no answer when it was to be marked
- **AND** the steps of `exec` with a marker run all the same, since one of them can wait for the page, and one line says that the title was not marked

##### Example: a selector that is not valid

- **WHEN** `click` runs with the selector `a[`
- **THEN** the command fails with what the page said about it, and the title is put back
- **AND** with `--mark-tab-persist` the marker stays

##### Example: Safari answers the click with "no such tab"

- **GIVEN** a click that closes its tab, which Safari answers with the error -1728
- **WHEN** `click a` runs with `--mark-tab` or `--mark-tab-persist`
- **THEN** the tab was clicked once, no other tab is clicked, and the command fails; the error says that the marked tab can have been clicked itself

##### Example: the tab leaves the pattern before it is marked

- **GIVEN** `--url a.example --first-match`
- **WHEN** `One` leaves the pattern after the tabs were looked up and before the mark
- **THEN** `Two` is marked and clicked, and the title of `One` is untouched

##### Example: a window without an id

- **GIVEN** Safari does not say the id of the window
- **WHEN** `click a` runs with `--mark-tab` or `--mark-tab-persist`, without a target or with `--window 1`, `--profile Work`, `--url a.example` or `--document 2`
- **THEN** no title is changed, nothing is clicked, and the error says that Safari did not say which window or tab this is
- **AND** with `--url` and `--document` that is so also when Safari says an id once it is asked for the window by its position
- **AND** the steps of `exec` with a marker run all the same, and one line says that the title was not marked
