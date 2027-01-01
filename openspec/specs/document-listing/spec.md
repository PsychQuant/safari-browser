# document-listing Specification

## Purpose

TBD - created by archiving change 'multi-document-targeting'. Update Purpose after archive.

## Requirements

### Requirement: List all Safari documents

The system SHALL provide a `documents` subcommand that prints every Safari tab across every window in `(window, tab-in-window)` enumeration order. The output SHALL be deterministic so that the tab coordinates shown in this command match the coordinates accepted by `--window <M> --tab-in-window <N>` on other subcommands. The output SHALL NOT hide background tabs within a window; every tab reachable via the Safari GUI SHALL appear.

The subcommand's default text output SHALL include at minimum: a global 1-indexed document counter, the window index, the tab-in-window index, the URL, and the tab title. Machine-readable output via `--json` SHALL include the same fields as named properties.

The text output SHALL print each tab title and each `[profile]` value (taken from the window name, which holds the page title as well) escaped the way the local-data commands escape their text fields (`LocalDataOutput.sanitizeTextField`): C0 controls (TAB, LF and CR included), DEL, C1 controls (U+0085 included), U+2028, U+2029 and bidirectional controls are printed as escapes, as are `"`, `\`, the em dash U+2014, the arrow U+2190 and each space that follows a space, so that page text cannot start a new line or a new column (#369). `--json` SHALL keep titles and profiles as Safari returned them.

This requirement supersedes any earlier behavior in which `documents` only enumerated one document per window (i.e., iterated Safari's `documents` collection). The canonical enumeration source SHALL be `tabs of windows`, consistent with the `human-emulation` principle that tab bar is ground truth.

#### Scenario: List documents shows every tab across windows

- **WHEN** Safari has two windows — window 1 with two tabs (`https://a.example/`, `https://b.example/`) and window 2 with one tab (`https://c.example/`)
- **AND** user runs `safari-browser documents`
- **THEN** stdout SHALL contain three lines corresponding to the three tabs in enumeration order
- **AND** each line SHALL include the window index and the tab-in-window index
- **AND** passing `--window 1 --tab-in-window 2` to any subsequent subcommand SHALL target the `https://b.example/` tab

#### Scenario: List documents on single-window single-tab Safari

- **WHEN** Safari has one window with one tab at `https://example.com/`
- **AND** user runs `safari-browser documents`
- **THEN** stdout SHALL contain a single line identifying the tab with window index `1` and tab-in-window index `1`

#### Scenario: List documents exposes background tabs

- **WHEN** Safari has one window with three tabs (`a`, `b`, `c`) where `b` is the current tab and `a`/`c` are background
- **AND** user runs `safari-browser documents`
- **THEN** stdout SHALL include all three tabs
- **AND** SHALL NOT omit the background tabs `a` and `c`

#### Scenario: Current tab indicator in output

- **WHEN** Safari has three tabs as in the previous scenario and user runs `safari-browser documents`
- **THEN** the output SHALL indicate which tab within each window is the current tab (e.g., via an asterisk, a column, or a JSON `is_current: true` field)
- **AND** the indicator SHALL be stable across invocations while tab state is unchanged

#### Scenario: a title cannot print a row in text mode

- **WHEN** a tab's title is `Real`, a line feed, `[9] * w1.t1  https://evil.test — Fake`
- **AND** user runs `safari-browser documents`
- **THEN** that tab prints one line, ending in `— Real\n[9] * w1.t1 \u{20}https://evil.test \u{2014} Fake`, and no line for `https://evil.test`
- **AND** `safari-browser documents --json` gives that tab's `title` with the line feed and the em dash unchanged

##### Example: a title that looks like a profile

- **GIVEN** a window of the default profile with a page titled `Work — Inbox`, and a window of the profile `Work` with a page titled `Inbox`
- **WHEN** user runs `safari-browser documents`
- **THEN** only the row of the second window has `[Work]`

#### Scenario: Cross-command tab enumeration consistency

- **WHEN** `safari-browser documents` reports N tabs
- **AND** user then runs `safari-browser upload --native ... --url <substring>` with a pattern that should match K of those tabs
- **THEN** the upload command's ambiguity error (when K > 1) SHALL list exactly those K tabs
- **AND** SHALL NOT list any tab absent from the `documents` output nor omit any tab that `documents` showed as matching

---
### Requirement: Machine-readable JSON output

The system SHALL support a `--json` flag on the `documents` subcommand that emits the same information as a JSON array. Each element SHALL be an object with at least the keys `index`, `url`, `title` and `window_id`. `window_id` SHALL be the AppleScript id of the window that holds the document (the value accepted by `--window-id`), the same value as `blocking_dialog.window_id`, and SHALL be `null` when Safari does not report it.

#### Scenario: Documents JSON output

- **WHEN** user runs `safari-browser documents --json`
- **THEN** stdout SHALL be a valid JSON array
- **AND** each element SHALL contain an integer `index`, a string `url`, and a string `title`

#### Scenario: Window id at the top level

- **WHEN** user runs `safari-browser documents --json`
- **AND** a document is in the window whose id is 4711
- **THEN** that element contains `"window_id": 4711`
- **AND** the same element's `blocking_dialog.window_id` is 4711

---
### Requirement: Empty Safari state

The system SHALL handle the case where Safari is running but has no documents open. In text mode the output SHALL be empty (no lines). In JSON mode the output SHALL be an empty array `[]`. The system SHALL NOT throw `noSafariWindow` when Safari is running but document-less.

#### Scenario: Running Safari with no documents

- **WHEN** Safari is running but has closed every window
- **AND** user runs `safari-browser documents`
- **THEN** stdout SHALL be empty or contain only a trailing newline
- **AND** the command SHALL exit with status 0

#### Scenario: Empty JSON output

- **WHEN** Safari is running but has no documents
- **AND** user runs `safari-browser documents --json`
- **THEN** stdout SHALL be exactly `[]` (optionally with a trailing newline)


<!-- @trace
source: multi-document-targeting
updated: 2026-04-13
code:
-->

---
### Requirement: Discovery aid for documentNotFound errors

Every tab that a `documentNotFound` listing names by window and tab number SHALL be a tab that `safari-browser documents` lists, with the same window and tab numbers, so a user experiencing a not-found error can run `safari-browser documents` and find the tab they meant. A listing that is not scoped names every tab in the same order; a listing that names fewer tabs — scoped by its cause (a miss on one window's tab names that window's tabs; a window-level miss names each window's current tab, and a window without a tab as such) or narrowed by `--profile` — names only tabs that `documents` lists. The two are not formatted alike, and they differ in what they show of a URL: the error's listing shows each URL redacted as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says, while `documents` prints URLs in full, because a person runs it on purpose to see them. A missing window named by `--window-id` is named by id instead: it lists no tab, or with `--profile` that profile's windows by their `window_id`, which `documents --json` reports (a window whose enumeration record has no id by Safari's number, marked `(no window id)`). When the target carries `--profile`, the listings in the closed list of the document-targeting requirement "Document not found surfaces discoverable error", and no others, keep these numbers and also name each window's id beside them (`window 3 tab 1 (window id 4711): …`), the `window_id` that `documents --json` reports, because with `--profile` `--window N` counts only that profile's windows and a number copied from the listing could select another window (#362). That list, not this sentence, says which listings these are.

#### Scenario: Error listing matches documents output

- **WHEN** a `documentNotFound` error that is not scoped (a URL substring that matches nothing) is raised with `availableDocuments` listing two URLs
- **AND** the user immediately runs `safari-browser documents`
- **THEN** both outputs SHALL refer to the same documents in the same index order

#### Scenario: a scoped listing names tabs that documents lists

- **WHEN** a `documentNotFound` error is scoped (window 2 has two tabs, window 1 has one, and `--window 2 --tab-in-window 99` misses)
- **THEN** the listing names window 2's two tabs, with their window and tab numbers, and each of them is a tab that `safari-browser documents` lists with the same numbers
- **AND** the number in front of each entry is its position in this listing; it is not promised to be what `--document N` takes

#### Scenario: a listing narrowed by a profile names window ids

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, and a `--url` target with `--profile Work` matches no tab
- **THEN** each entry names Safari's window and tab numbers, the ones `safari-browser documents` lists, and its window's id, as in `window 3 tab 1 (window id 4711): …`
- **AND** the window id and tab number of an entry, given as `--window-id W --tab-in-window M`, select the tab that entry names, with or without `--profile Work`

#### Scenario: a query is elided in the error and complete in documents

- **WHEN** a listed tab's URL is `https://cdn.example.org/f.pdf?X-Signature=SECRET`
- **THEN** the error's listing shows `https://cdn.example.org/f.pdf?…`
- **AND** `safari-browser documents` shows the full URL

---
### Requirement: The document list is read again when it changed during the read

`documents`, the `documents` step of `exec`, and `open --new-window --profile P --allow-hid` before it presses the menu item (it has to know every window that is there), SHALL read the window enumeration again when a read of it fails in one of two ways, and only these two: Safari answers AppleScript error -1719 or -1728 (it could not get a tab or a window, as when a tab closes between the count of its window's tabs and the read of them), or the decoder refuses the list because one window was read at two positions (the window-enumeration requirement "The enumeration decoder fails closed"). The system SHALL make at most 3 reads for one listing. A list SHALL be printed only from a read that succeeded: a row that could not be read SHALL NOT be left out of a printed list.

When the last read fails with -1719 or -1728, the command SHALL fail with an error that says on how many of the reads Safari gave that answer (on each of them, or on some of them with one window read twice on the rest), that a tab or window closing during a read does this, and that the same error every time can mean a tab or window that Safari cannot read, and that ends with Safari's last error. When the last read is refused because one window was read at two positions, the command SHALL fail with the decoder's error for that read. Any other failure (a timeout, a list that fails any other check of the decoder) SHALL NOT be read again and SHALL fail the command as it is, on the read it happens on.

This requirement applies to these three callers only. After the press, `open --new-window --profile P --allow-hid` lists the windows as the page-visibility requirement "A new window in a profile is told by its id" says. A command that resolves a target (`tab`, any other `open`, the targeting flags) reads the enumeration once and fails on either of the two failures above. A tab that opens in a window after the last count of that window's tabs is not an error and is not read again: the list then lacks one tab of that window, its last one when the tab opened before the window's tabs were read, and the new one when it opened after.

#### Scenario: a tab closes during the read

- **WHEN** the first read of the enumeration fails with AppleScript error -1719 and the second succeeds
- **AND** user runs `safari-browser documents --json`
- **THEN** stdout is the list of the second read, and the command exits with status 0
- **AND** the enumeration was read twice

#### Scenario: every read finds a tab or window gone

- **WHEN** three reads of the enumeration fail with AppleScript error -1719
- **AND** user runs `safari-browser documents --json`
- **THEN** the command fails and prints no list
- **AND** the error starts `Safari answered that a tab or window was not there on each of 3 reads of its tabs` and ends with Safari's last error
- **AND** the enumeration was read three times, not four

#### Scenario: a new window is asked for while a tab closes

- **WHEN** the first read of the enumeration fails with AppleScript error -1719 and the second succeeds
- **AND** user runs `safari-browser open https://example.org/ --new-window --profile Work --allow-hid`
- **THEN** the menu item is pressed once, after the second read
- **AND** when three reads fail in this way, nothing is pressed and the command fails with the error of the scenario above

#### Scenario: the reads fail in two ways

- **WHEN** the first read has one window at two positions and the second and third fail with AppleScript error -1719 or -1728
- **THEN** the error says `on 2 of 3 reads of its tabs, the last read included, and one window was read twice on the rest`
- **AND** it does not say `on each of`

#### Scenario: the last read has one window at two positions

- **WHEN** the first two reads each fail in one of the two ways above, in either order, and the third read has one window at two positions
- **THEN** the command fails with the decoder's error, which says the windows changed while they were read and to run the command again

#### Scenario: a timeout is not read again

- **WHEN** the first read of the enumeration fails with AppleScript error -1712
- **THEN** the command fails with that error after one read

#### Scenario: a command that resolves a target reads once

- **WHEN** a read of the enumeration made to resolve a target fails with AppleScript error -1719
- **THEN** the command fails with Safari's error after one read

---
### Requirement: Reuse repeated listing fields

Text listings SHALL avoid constructing unused profile fields and reuse identical adjacent presentation values only within one invocation.

#### Scenario: Reuse repeated listing fields

- **WHEN** adjacent tabs share a window or use canonically equivalent but byte-distinct profile names
- **THEN** each row preserves its own original profile bytes, coordinates, visibility and dialog suffix.

<!-- @trace
source: idd-651-listing-fields
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/DialogListingRenderingTests.swift
  - Sources/SafariBrowser/Utilities/WindowDialogObservation.swift
  - Sources/SafariBrowser/Commands/DocumentsCommand.swift
  - Sources/SafariBrowser/Commands/TabsCommand.swift
-->
