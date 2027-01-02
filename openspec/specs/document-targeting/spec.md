# document-targeting Specification

## Purpose

TBD - created by archiving change 'multi-document-targeting'. Update Purpose after archive.

## Requirements

### Requirement: Target document selection via CLI flags

The system SHALL provide a set of global CLI flags that select the target Safari document for any subsequent subcommand. The flags fall into three mutually exclusive groups:

1. **URL-matching flags** (all mutually exclusive with each other and with the remaining groups): `--url <substring>`, `--url-exact <url>`, `--url-endswith <suffix>`, `--url-regex <pattern>`.
2. **Index-based flags** (mutually exclusive with each other and with group 1): `--window <n>`, `--window-id <id>`, `--tab <n>`, `--document <n>`. `--window <n>` counts windows from the front; `--window-id <id>` names a window by its stable id (see "Target a window by its stable id").
3. **Composite same-URL escape hatch**: `--window <n>` or `--window-id <id>` combined with `--tab-in-window <m>` targets the `m`-th tab of that window. This composite SHALL be rejected if paired with any flag from group 1, or with `--tab` or `--document`.

If neither a target flag nor a profile is given, also no preferred one (#554), and one window is open, the system SHALL default to the first document in Safari's document collection (`document 1`). With several windows it SHALL refuse the command (see "Several windows need a target", #287). If more than one flag is supplied in a way that violates the exclusivity rules, the system SHALL reject the invocation with a validation error before executing the subcommand.

#### Scenario: Default targeting with no flags

- **WHEN** user runs `safari-browser get url` with no target flag and one window is open
- **THEN** the system resolves the target to `document 1` of Safari
- **AND** the command returns the URL of that document

#### Scenario: URL substring targeting

- **WHEN** user runs `safari-browser get --url "plaud" url`
- **AND** Safari has multiple documents, one of which has `https://web.plaud.ai/` as its URL
- **THEN** the system resolves the target to the first document whose URL contains the substring `plaud`
- **AND** the command returns `https://web.plaud.ai/`

#### Scenario: URL exact targeting

- **WHEN** user runs `safari-browser get --url-exact "https://web.plaud.ai/" url`
- **AND** Safari has a document whose URL equals `https://web.plaud.ai/` exactly
- **THEN** the system resolves the target to that document
- **AND** the command returns `https://web.plaud.ai/`

#### Scenario: URL endsWith targeting

- **WHEN** user runs `safari-browser get --url-endswith "/play" url`
- **AND** Safari has a document whose URL ends with `/play`
- **THEN** the system resolves the target to that document
- **AND** the command returns the full URL of that document

#### Scenario: URL regex targeting

- **WHEN** user runs `safari-browser get --url-regex "lesson/[a-f0-9-]+$" url`
- **AND** Safari has a document whose URL matches the regex
- **THEN** the system resolves the target to that document
- **AND** the command returns the full URL

#### Scenario: Window index targeting

- **WHEN** user runs `safari-browser get --window 2 url`
- **AND** Safari has at least two windows
- **THEN** the system resolves the target to the document of the second window (1-indexed)
- **AND** the command returns that window's document URL

#### Scenario: Document index targeting

- **WHEN** user runs `safari-browser get --document 3 url`
- **AND** Safari has at least three documents in its document collection
- **THEN** the system resolves the target to `document 3`
- **AND** the command returns that document's URL

#### Scenario: Tab alias for document

- **WHEN** user runs `safari-browser get --tab 2 url`
- **THEN** the system treats `--tab 2` identically to `--document 2`
- **AND** the command returns the URL of `document 2`

#### Scenario: Mutually exclusive URL flags rejected

- **WHEN** user runs `safari-browser get url --url plaud --url-endswith /play`
- **THEN** the system SHALL print a usage error identifying the conflicting URL flags
- **AND** the system SHALL exit with a non-zero status before invoking any Safari operation

#### Scenario: URL flag combined with window index rejected

- **WHEN** user runs `safari-browser get url --url plaud --window 2`
- **THEN** the system SHALL print a usage error identifying the mutually exclusive flags
- **AND** the system SHALL exit with a non-zero status before invoking any Safari operation

---
### Requirement: Document reference resolution

The system SHALL expose a `TargetDocument` value type with exactly five cases (`frontWindow`, `windowIndex(Int)`, `urlMatch(UrlMatcher)`, `documentIndex(Int)`, `windowTab(window: Int, tabInWindow: Int)`) and a resolution helper that maps each case to a valid AppleScript document reference expression or delegates to the native-path resolver. The reference expression MUST be safe to interpolate inside `tell application "Safari" to ...` without additional escaping beyond the existing `escapedForAppleScript` string helper.

The `.urlMatch` case SHALL delegate URL matching to the `UrlMatcher` value's own matching function; the AppleScript reference path SHALL NOT attempt to express matcher variance via the AppleScript term `first document whose URL contains "..."` — instead it SHALL enumerate tabs via `SafariBridge.listAllWindows()`, apply `UrlMatcher.matches` in Swift, and dispatch to the resolved `(windowIndex, tabInWindow)` pair. This preserves the unified fail-closed policy uniformly across all matcher cases.

#### Scenario: Front window resolves to document 1

- **WHEN** `TargetDocument.frontWindow` is resolved
- **THEN** the returned AppleScript reference SHALL be `document 1`

#### Scenario: Window index resolves to document of window n

- **WHEN** `TargetDocument.windowIndex(2)` is resolved
- **THEN** the returned AppleScript reference SHALL be `document of window 2`

#### Scenario: urlMatch contains resolves via enumeration

- **WHEN** `TargetDocument.urlMatch(.contains("plaud"))` is resolved
- **AND** Safari has exactly one tab whose URL contains `plaud`
- **THEN** the resolver SHALL enumerate windows via `listAllWindows`
- **AND** SHALL dispatch to the matching `(windowIndex, tabInWindow)` pair
- **AND** the final AppleScript reference SHALL target that specific tab

#### Scenario: urlMatch endsWith resolves via enumeration

- **WHEN** `TargetDocument.urlMatch(.endsWith("/play"))` is resolved
- **AND** Safari has exactly one tab whose URL ends with `/play`
- **THEN** the resolver SHALL enumerate windows via `listAllWindows`
- **AND** SHALL dispatch to the matching `(windowIndex, tabInWindow)` pair

#### Scenario: Document index resolves to document n

- **WHEN** `TargetDocument.documentIndex(3)` is resolved
- **THEN** the returned AppleScript reference SHALL be `document 3`

#### Scenario: windowTab resolves to tab of window

- **WHEN** `TargetDocument.windowTab(window: 1, tabInWindow: 2)` is resolved
- **THEN** the returned AppleScript reference SHALL target `tab 2 of window 1`


<!-- @trace
source: url-matching-pipeline
updated: 2026-04-24
code:
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonDispatch.swift
  - Sources/SafariBrowser/Commands/CookiesCommand.swift
  - Tests/SafariBrowserTests/SafariBridgeTargetTests.swift
  - Sources/SafariBrowser/Commands/MouseCommand.swift
  - Sources/SafariBrowser/Commands/OpenCommand.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/PressCommand.swift
  - Sources/SafariBrowser/Commands/WaitCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/UrlMatcher.swift
  - Tests/SafariBrowserTests/WindowIndexResolverTests.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/SaveImageCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonRouter.swift
  - Tests/SafariBrowserTests/FirstMatchTests.swift
  - Sources/SafariBrowser/Commands/PdfCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Tests/SafariBrowserTests/ResolverConvergenceTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/Commands/FindCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - CHANGELOG.md
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/ReloadCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/TargetOptions.swift
  - Sources/SafariBrowser/Commands/StorageCommand.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
  - Sources/SafariBrowser/Commands/ScrollCommand.swift
  - Tests/SafariBrowserTests/ResolveNativeTargetPlumbingTests.swift
  - Sources/SafariBrowser/Commands/BackCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/ForwardCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Sources/SafariBrowser/Commands/SetCommand.swift
  - Sources/SafariBrowser/Commands/ErrorsCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonServeLoop.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Tests/SafariBrowserTests/DaemonAppleScriptHandlerTests.swift
  - Tests/Fixtures/save-image-test.html
  - Sources/SafariBrowser/Commands/CloseCommand.swift
  - Tests/SafariBrowserTests/UrlMatcherTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/Issue28RegressionTests.swift
  - Tests/SafariBrowserTests/TargetOptionsTests.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Tests/e2e-test.sh
-->

---
### Requirement: Read-only query bypasses window-level modal blocks

The system SHALL route read-only document queries (getting URL, text, source, executing JavaScript) through document-scoped AppleScript references (`document N`), not window-scoped references (`current tab of front window`). The title is the one exception (#599): for a window, Safari names the document as it names the window, with the profile in front of the title, so the title SHALL be asked of the tab: of the current one for a target that names a window only. `get title` SHALL answer the title without the profile for every target. This bypass SHALL remain effective even when Safari's front window has an active modal file dialog sheet that blocks window-scoped AppleScript dispatch.

#### Scenario: Get URL succeeds while front window shows modal sheet

- **WHEN** Safari's front window currently displays a modal file dialog sheet
- **AND** user runs `safari-browser get url`
- **THEN** the command SHALL return the URL within the default process timeout (30 s)
- **AND** the command SHALL NOT hang waiting for the sheet to be dismissed

#### Scenario: Read-only query respects target override during modal block

- **WHEN** Safari has two documents and the front window has a modal sheet open
- **AND** user runs `safari-browser get --document 2 url`
- **THEN** the command returns document 2's URL without waiting for the modal

#### Scenario: The title is the page's own

- **WHEN** a page titled `hello` is the current tab of window 101, which belongs to the profile `Work`
- **THEN** `get title` SHALL answer `hello` for each of these

##### Example: each target

| Target | Asked |
|--------|-------|
| `--window-id 101` | the name of the current tab of window 101 |
| `--window 1`, `--profile Work`, no target | the name of the current tab of that window |
| `--window-id 101 --tab-in-window 1`, `--url` | the name of that tab |

#### Scenario: Get title succeeds while a file panel or a question is open

- **WHEN** a window shows a file panel, or a page shows an `alert`
- **THEN** `get title --window-id` SHALL answer the title without waiting for it to be closed

---
### Requirement: Document not found surfaces discoverable error

When the user supplies a target flag that does not match any document (URL substring not found, window index out of range, document index out of range), the system SHALL throw `SafariBrowserError.documentNotFound(pattern: String, availableDocuments: [String])`. The error description MUST list the tabs the miss is about — every tab for an unscoped miss; for a scoped miss fewer (a miss on one window's tab lists that window's tabs, a window-level miss lists each window's current tab) — each with its URL shown as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says, and, whenever it lists any URL, MUST say that `safari-browser documents` prints the URLs in full (an empty listing has no URL to say it about), so the user can correct their target from the listing or, when the difference is in a query, from `safari-browser documents`. A missing window named by `--window-id` is the exception: it names one window and SHALL list no tab, except that with `--profile` it SHALL list that profile's windows, a window whose enumeration record has an id by that id and one whose record has none by Safari's number, marked `(no window id)`. A `--window N` that was resolved to its window id at command start (see "Window number resolved to its id at command start") and whose window or tab is gone later in the command is item 8 below, not item 2. When the system enumerates Safari again to list what is open after a miss and that enumeration fails, the listing SHALL be one note saying that the open tabs could not be listed, naming only the kind of failure (an AppleScript error code, a timeout, a malformed list) and never the error's own text; it SHALL NOT say that no document, or no window of a profile, is open, and the hint SHALL NOT say that listed entries carry coordinates (#362).

With `--profile`, `--window N` counts only that profile's windows, while a listing shows Safari's own window numbers, so a number copied from a listing into `--window N` with `--profile` can select another window (#362). When the target carries `--profile` (for item 2, when the target carries it or its caller passes it beside the target), the listings of the following misses SHALL name each listed window's id beside Safari's own window number (`window 3 tab 1 (window id 4711): …`), and an entry from an enumeration record that carries no id SHALL say `(no window id)` instead. Their hint SHALL NOT point at `--window N` with `--profile`, and SHALL say how each kind of entry is targeted: an entry that names an id with `--window-id W`, adding `--tab-in-window M` where the entry names a tab, with or without `--profile` (for item 7, without `--profile` or with the profile its brackets name); an entry marked `(no window id)` with `--window N`, adding `--tab-in-window M` where the entry names a tab, without `--profile`. When every entry names an id the hint gives only the first way, when no entry does only the second, and when the listing has both kinds of entry it gives both, each for its kind:

1. a resolved tab whose window is no longer there when the resolver checks it again: a `.resolvedTab` or `.anchoredCurrentTab` target that re-enters the resolver (`listing(_:within:scope:)`);
2. a tab that disappeared during a command, as `runTargetedAppleScript` translates the error, when the target carries the profile or its caller passes the profile beside a target that does not. The callers that pass it are these, and only these: `get url`, `get title` and `get source`; the bridge's text read (`getCurrentText`), which passes the profile so that the bridge treats it as it treats the three readers above, although no command passes a profile to it: the `get text` command resolves its target before calling it and passes none, so `get text` itself is unchanged (see the #368 exception); the JavaScript dispatch of `doJavaScript` for a `--window N` or `--window N --tab-in-window M` target that is still a position because its window id could not be read at command start (#354); and, for every step after their resolution, the window-level commands of "Window-level commands act on the window they resolved": `close`, `pdf`, `screenshot`, `upload` on its native paths, and `open` when it shows a page that is open. The miss line of this translation repeats the target as it was given to the translation: what was typed, which for `--window N --profile P` is the profile's ordinal while the entries show Safari's numbers; or, for those window-level commands, the target their resolution produced, which is `window id W`, or `window id W tab T` (followed by ` (matched: …)` for a tab found by its URL), the pattern of item 8 for a `--window N` resolved at command start, and Safari's own window number only in the cases of that requirement that keep the position. When such a command was given `--window-id W` (with or without `--tab-in-window T`) or `--profile` alone, and carries `--profile`, the miss is the `--window-id` miss of the first paragraph: its pattern ends with ` (profile: "P")` and it lists that profile's windows by id, or, when window `W` is still open and belongs to the profile but has no tab at the position named, that window's tabs, each with the window's id. A tab found by `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab` or `--document` under `--profile` is a resolved tab that carries the profile: its miss has no such suffix and lists that profile's tabs with their window ids, as item 1 does;
3. a URL target (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) that matches no tab;
4. `--window N --tab-in-window M` whose tab number is out of range in that window;
5. `--document N` with `N` below 1, which only a direct caller of the resolver can produce: the command line rejects `--document` below 1 before any target is resolved;
6. `--document N` beyond the last tab, whose entries name windows, not tabs;
7. a target other than `--window-id` whose `--profile` matches no open window when the resolver filters the windows by profile (`pickNativeTarget`). Its listing names every open window, each with its id and then its profile in brackets, or `[(no profile)]` for a window that has none (no `--profile` selects such a window) (`window 2 (window id 303) [Work]: …`). The id, or `(no window id)`, comes before the bracketed profile because the profile is read from the window name and the title of the current tab (window-enumeration), and when the two do not fit, part of a page title can be taken for it, which can hold any text: the hint SHALL read which entries carry an id only from the text before the bracket, which the system writes from numbers, so that no profile name (one that spells `] (window id 999): `, or one that holds a line separator) changes which ways to retarget the hint gives (#374). Its hint says that no window of that profile is open; when some listed window has a profile, that the listed windows belong to other profiles and to check the `--profile` name against them, and when none has, that none of them has a profile and no `--profile` selects them; when some listed entry names an id, that `--window-id W` selects that window without `--profile`, or, where its brackets name a profile, with that profile (not with the `--profile` that was given, which matches no window); and that an entry without an id is targeted with `--window N` without `--profile`. When no entry names an id, the hint gives only that last way. The other misses for a profile with no open window (a `--window-id` target, the translation in item 2, a resolved tab that carries the profile, and `tabs` when the profile's last window closes during the command and its record carried an id; when the record had none, `tabs` resolves what was typed again and gets this item's listing) list only the note `(no window of profile "P" is open)`, under the last exception below.
8. a `--window N` or `--window N --tab-in-window M` target resolved to its window id at command start whose window or tab is gone later in the command (#354). Its pattern names what was typed and the id, `window N (window id W at command start)` or `window N tab M (window id W at command start)`. A tab that is gone from a window that is still open lists that window's tabs, with or without `--profile`. A window that is gone lists, when the caller passes the profile beside the target (the callers of item 2 and every command that passes `--profile` to each call), that profile's tabs, or the note `(no window of profile "P" is open)`; without the profile it lists one note, which says that the command did not move on to the window now in that position and is one of two, a closed list: (i) when a lookup that names only the window did not find it (a read of its position, or an enumeration), the note says the window is no longer open; (ii) when the failed step named the window's current tab and nothing is looked up afterwards (a target without `--tab-in-window`), the note says that the window, or its current tab, could not be found, because a window that has no tab gives that step the same answer. When the listing of a pinned miss holds only notes, its hint is one of three, a closed list, and each points at `safari-browser documents` and says the command did not move on to the window now in that position: (a) the listing says the current tab could not be read (the anchor of `js`, `wait` or `save-pdf` got no answer): the window could not be read just now, and nothing says it closed; (b) the pattern names a tab: the window is no longer open, or no longer has that tab; (c) otherwise: the window is no longer open, or its current tab could not be found (the note above the hint says which of the two is known). A listing whose follow-up enumeration failed gets the hint of the scenario "the enumeration after a miss fails" instead, whatever the pattern.

This list is closed: no other listing is promised to name window ids, by analogy or otherwise. These listings under `--profile` do not, each for its own reason:

- the window-out-of-range misses of `--window N` and `--window N --tab-in-window M` label each window by the profile's own ordinal, adding `(Safari window N)` where the two differ, and `--window N` takes that ordinal correctly under `--profile`; their hint asks for `--window N` alone (see the paragraph on entries that name a window below);
- a `--window-id` miss under `--profile` (whose listing `tabs` also reports when the window it read closed) and `--window-id W --tab-in-window M` with a tab out of range name each window that has an id by that id alone (`window id 303: …`), with no Safari number beside it. A record without an id is named by Safari's number instead (`window 3 (no window id): …`), and the hint treats these entries as it treats the entries of the list above, with and without an id;
- the translation for callers that hand it a positional target without the profile, which are not yet scoped; they list every profile's tabs with Safari's numbers. Since #353 the native `upload` path (the tab script and the read that checks the target; its worker holds an id) and the window read of `screenshot` are not among them when they name the window by its id: they pass the profile, as item 2 says. When no id is available for the window (the second case of "Window-level commands act on the window they resolved" that keeps the position), the native `upload` read and `screenshot`'s two positional reads still hand the translation Safari's window number without the profile. The follow-up reads (length, progress, chunks, cleanup) of a large JavaScript result (`doJavaScriptLarge`, which `snapshot` uses) were such callers until #372; they now receive the target that the call resolved within the profile before it stored the result (the requirement "A large JavaScript result under a profile resolves a positional target once"). Where that resolution is still a position, because the enumeration record carries no window id, a miss that those reads report lists every profile's tabs with Safari's numbers, as before;
- `ambiguousWindowMatch` is a different error, and it is outside the scope of #362 by the maintainer's decision. Under `--profile` its candidates still show Safari's numbers beside advice about `--window N`, which is tracked in #370;
- the translation in item 2 for a target that `--profile` resolved to a position because its enumeration record carries no window id, when the target reaches the translation without the profile (as through `get text`): it lists every profile's tabs with Safari's numbers and no ids (#368);
- the listing that the `--first-match` fallback gives when nothing matches names every window, not only the profile's, and it is reached only after the profile's windows matched more than once, so it is not reached;
- a listing that is empty or made only of notes, such as `(no window of profile "P" is open)`, names no window and so no id. The hint of such a positional miss cannot name ids either: it says that no tab is listed, to read coordinates from `safari-browser documents` and to use `--window N --tab-in-window M`, or `--window N` alone when the miss names a window and no tab (`window 4`), warning that under `--profile` N counts only that profile's windows.

A positional hint for entries that carry no window id SHALL name `--tab-in-window M` only where an entry names a tab (#371). When every entry names a tab (`window 2 tab 1: …`) it asks for `--window N --tab-in-window M`, as before. When no entry names a tab (a window number out of range, whose entries are `window 1: …` or `window 1 (Safari window 2): …`, and `--document N` beyond the last tab without `--profile`, whose entries are `window 1: … (1 tab(s))`) it SHALL say that each entry names a window, not a tab, and ask for `--window N` alone, the number after `window` in the entry; for a `--document N` miss it also says how `--document N` numbers the tabs. A listing with both kinds of entry, which no producer builds, asks for `--window N`, adding `--tab-in-window M` where the entry names a tab. `tabs` accepts `--window N` and `--window-id W` and rejects `--tab-in-window`; `tabs --window N` for a window that is not open, with or without `--profile`, and `tabs --window N` with no Safari window at all SHALL get a hint that does not name `--tab-in-window`. (A `tabs` miss whose listing holds an entry marked `(no window id)` still gets the hint for such entries, which adds `--tab-in-window M` where the entry names a tab; none of its entries does.)

Under `--profile`, the listings of items 1 to 5 and 8 have no tab to name when the windows they are about have no tabs. Such a listing SHALL NOT be passed empty, because an empty listing renders as `(no Safari documents are currently open)`, a claim nobody checked: Safari has windows open, that profile's among them (#373). (The listing of item 7 is empty only when Safari has no window at all, and stays empty.) It SHALL be one note that says what the enumeration found. A listing of the profile's tabs (items 1, 2, 3 and 5, and the gone window of item 8) SHALL be `(no window of profile "P" has a tab)` when windows of the profile are open and none has a tab; the translation in item 2 SHALL say `(no window of profile "P" is open)` only when the enumeration lists no window of that profile. A listing of one window's tabs (item 4, `--window-id W --tab-in-window M` with a tab out of range, and the open window of item 8) SHALL be `(the window has no tabs)` when that window has none. These notes begin with `(`, so the hint is the one a listing without entries gets. Without `--profile` an empty listing is unchanged: it still renders as `(no Safari documents are currently open)`, also when it is the listing of one window that has no tabs while other windows have some.

#### Scenario: URL substring with no matching document

- **WHEN** Safari has documents `[https://web.plaud.ai/, https://platform.claude.com/]`
- **AND** user runs `safari-browser get --url xyz url`
- **THEN** the system SHALL throw `documentNotFound` with `pattern: "xyz"` and `availableDocuments` listing both URLs
- **AND** the error description SHALL contain both `https://web.plaud.ai/` and `https://platform.claude.com/`

#### Scenario: Window index out of range

- **WHEN** Safari has one window
- **AND** user runs `safari-browser get --window 5 url`
- **THEN** the system SHALL throw `documentNotFound` identifying the requested window index
- **AND** the error description SHALL list available windows

#### Scenario: a window number out of range asks for a window only

- **WHEN** Safari has three windows
- **AND** user runs `safari-browser tabs --window 9`
- **THEN** the listing names each window, as in `window 1: …`
- **AND** the hint says that each entry names a window, not a tab, and asks for `--window N`
- **AND** the hint does not name `--tab-in-window`, which `tabs` rejects

#### Scenario: a tab number out of range still asks for a window and a tab

- **WHEN** Safari window 2 has two tabs
- **AND** user runs `safari-browser get --window 2 --tab-in-window 99 url`
- **THEN** the listing names the two tabs of window 2, as in `window 2 tab 1: …`
- **AND** the hint asks for `--window N --tab-in-window M`

#### Scenario: a miss under a profile names window ids

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404
- **AND** user runs `safari-browser get --url xyz --profile Work url` and no tab of `Work` matches
- **THEN** the listing names `window 2 tab 1 (window id 303): …` and the other tabs of `Work` the same way, and no tab of another profile
- **AND** the hint points at `--window-id W --tab-in-window M`
- **AND** `--window-id 303 --tab-in-window 1 --profile Work` selects the tab the first entry names

#### Scenario: a profile whose windows have no tabs

- **WHEN** the windows of the profile `Work` are open and none of them has a tab, and a window of another profile has tabs
- **AND** user runs `safari-browser get --url xyz --profile Work url`
- **THEN** the listing is the one note `(no window of profile "Work" has a tab)`
- **AND** the error does not say that no Safari documents are open, nor that no window of the profile is open

#### Scenario: a tab that disappeared while the profile's windows have no tabs

- **WHEN** a command's target under `--profile Work` is gone when the command reads it, and the enumeration that follows lists a window of `Work` that has no tabs
- **THEN** the listing is the one note `(no window of profile "Work" has a tab)`, not `(no window of profile "Work" is open)`

#### Scenario: a profile with no open window lists the others with their ids

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and no window of the profile `Wrok` is open
- **AND** user runs `safari-browser tabs --profile Wrok`
- **THEN** the listing names every open window with its id and its profile, as in `window 2 (window id 303) [Work]: …`
- **AND** the hint says that no window of that profile is open and points at `--window-id W`, not at refining a `--url` substring and not at `--window N`
- **AND** `--window-id 303`, with or without `--profile Work`, selects Safari window 2

#### Scenario: a profile name that spells an id label does not change the hint

- **WHEN** no window of the profile `Wrok` is open, and the one open window has no window id in its enumeration record and a window name that gives it the profile `x] (window id 999): y`
- **AND** user runs `safari-browser tabs --profile Wrok`
- **THEN** the listing is `window 1 (no window id) [x] (window id 999): y]: …`
- **AND** the hint does not offer `--window-id W`, and says that the listed window is targeted with `--window N` without `--profile`

#### Scenario: a profile name that holds a line separator keeps both ways to retarget

- **WHEN** no window of the profile `Wrok` is open, one open window has a window id and another has none, and both have a profile name that holds U+2028
- **THEN** the hint gives `--window-id W` for the entry that names an id and `--window N` without `--profile` for the entry marked `(no window id)`

#### Scenario: the enumeration after a miss fails

- **WHEN** a command's target was found, is gone when the command reads it, and the enumeration that would list the open tabs fails with AppleScript error -1712
- **THEN** the error lists one note saying the open tabs could not be listed, with `AppleScript error -1712`
- **AND** the error does not say that no document is open, nor that no window of a profile is open, and contains no text of the AppleScript error message

#### Scenario: the enumeration after a miss comes back malformed

- **WHEN** a command's target is not found and the enumeration that would list the open tabs fails with `windowEnumerationCorrupt`
- **THEN** the error lists one note saying the open tabs could not be listed, naming a malformed list
- **AND** the note contains no text of the corruption reason

#### Scenario: a pinned window that closes under a profile lists the profile's tabs by id

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and user runs `safari-browser get url --window 2 --profile Work`
- **AND** window 404 closes after the command read its id and before it reads the URL
- **THEN** the pattern is `window 2 (window id 404 at command start)`, the listing is `window 2 tab 1 (window id 303): …` and the other tabs of `Work`, and no tab of another profile
- **AND** the hint points at `--window-id W`, not at `--window N`

##### Example: misses of window-level commands under a profile

Safari's windows, front to back: window 1 has id 4711, belongs to the profile `Home` and has tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Windows 2 and 3 belong to the profile `Work`. Tab 1 is the current tab of each window.

| Miss worded for | State when it is worded | Pattern | Listing |
| --- | --- | --- | --- |
| `window id 5822`, with `--profile Work` | window id 5822 is closed | `window id 5822 (profile: "Work")` | `window id 6933: https://work.example/b1` |
| `window id 5822 tab 2`, with `--profile Work` | window id 5822 is closed | `window id 5822 tab 2 (profile: "Work")` | `window id 6933: https://work.example/b1` |
| `window id 5822 tab 2`, with `--profile Work` | window id 5822 is open with one tab | `window id 5822 tab 2 (profile: "Work")` | that window's one tab, `… (window id 5822): https://work.example/a1` |
| `window id 5822`, with `--profile Work` | only window 1 is open | `window id 5822 (profile: "Work")` | `(no window of profile "Work" is open)` |
| `window id 4711 tab 9`, with `--profile Work` | all three windows are open | `window id 4711 tab 9 (profile: "Work")` | the two windows of `Work`, by id; no tab of `Home` |
| `window id 5822`, without `--profile` | window id 5822 is closed | `window id 5822` | one note; no AppleScript is sent to list anything |
| `close --window-id 5822 --profile Work` | window id 5822 closes after the resolution | `window id 5822 (profile: "Work")` | `window id 6933: https://work.example/b1`; nothing is closed |
| `close --profile Work` | window id 5822 closes after the resolution | `window id 5822 (profile: "Work")` | `window id 6933: https://work.example/b1`; nothing is closed |
| `close --document 2 --profile Work` (tab 2 of window id 5822) | window id 5822 closes after the resolution | `window id 5822 tab 2`, with no suffix | `window 2 tab 1 (window id 6933): https://work.example/b1`; nothing is closed |

---
### Requirement: Native path URL resolution to window index

The system SHALL resolve `TargetOptions` into a physical Safari window before any window-scoped AppleScript operation, any keystroke and any file dialog. The resolver SHALL accept all four targeting flags (`--url`, `--window`, `--tab`, `--document`) for window-only primitives (`upload --native`, `upload --allow-hid`, `close`, `pdf`, `screenshot`) and map them to that window's index, to its stable id when one can be read, and, when the flag names a tab, to the position of that tab inside the window, using the following rules:

1. `--window N` (or no flag → front window): window N (or window 1 for the front window). For these primitives `--window N` reaches the resolver already resolved to the window's id by "Window number resolved to its id at command start", unless that id could not be read.
2. `--document N` / `--tab N`: map the Nth entry in Safari's document collection to the physical window that currently owns that document, and return that window's index.
3. `--url <pattern>`: enumerate all Safari documents in window order, select the window whose document URL contains `<pattern>` as a substring, and return that window's index, together with the URL read for the matching tab.

What these primitives do with the result is defined by "Window-level commands act on the window they resolved".

The resolver SHALL execute entirely within a single Swift process invocation (no shell subprocess chaining), and SHALL be stateless across resolver calls within the same process (no caching of prior results).

#### Scenario: Resolver accepts --url for native upload

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/` and one showing `https://github.com/`
- **AND** user runs `safari-browser upload --native "input[type=file]" "/tmp/audio.mp3" --url plaud`
- **THEN** the system SHALL resolve `--url plaud` to the window index of the plaud window
- **AND** SHALL open the file dialog in that resolved window
- **AND** SHALL NOT reject the invocation at validation time

#### Scenario: Resolver accepts --window for backward compatibility

- **WHEN** user runs `safari-browser upload --native "input[type=file]" "/tmp/file.mp3" --window 2`
- **AND** window 2 has id 5822 when the command starts
- **THEN** the system SHALL raise `window id 5822` and use the file dialog in it
- **AND** SHALL NOT reject the invocation at validation time

#### Scenario: Resolver accepts --document for native path

- **WHEN** Safari has three documents spread across two windows
- **AND** user runs `safari-browser screenshot --document 3 /tmp/shot.png`
- **THEN** the system SHALL identify which physical window owns the third document in Safari's document collection
- **AND** SHALL dispatch the screenshot capture against that window

##### Example: what the resolver returns

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Flag | Window index | Window id | Tab in the window | URL read for the tab |
| --- | --- | --- | --- | --- |
| `--url a2` | 2 | 5822 | 2 | `https://work.example/a2` |
| `--url-regex 'home.*/1$'` | 1 | 4711 | 1 | `https://home.example/1` |
| `--document 4` | 2 | 5822 | 1 | (none) |
| `--window-id 5822 --tab-in-window 2` | 2 | 5822 | 2 | (none) |
| `--window-id 5822` | 2 | 5822 | (none) | (none) |

---
### Requirement: Window ambiguity surfaces deterministic error

When a `--url <pattern>` targeting flag matches the URLs of more than one tab (in one window or in several), the system SHALL reject the invocation with `SafariBrowserError.ambiguousWindowMatch(pattern: String, matches: [(windowIndex: Int, tabIndex: Int, url: String)])`. The error description MUST list every matching window index, tab index and URL (shown as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says) and MUST say that `safari-browser documents` prints the URLs in full, so the user can retarget with a more specific substring or with `--window N --tab-in-window M` (the numbers listed are Safari's own window and tab numbers). Under `--profile` (#370), where the `--window` number counts only that profile's windows, the error SHALL also carry `windowIDs: [Int?]`, one element per match in the order of `matches`, and each listed candidate SHALL name its window's id the way the listings of the requirement "Document not found surfaces discoverable error" do, `[window 2 tab 2 (window id 303)]`, or `(no window id)` for an enumeration record without one; the advice SHALL then be `--window-id W --tab-in-window M`, with or without `--profile`, for a candidate that names an id, and `--window N --tab-in-window M` without `--profile` for one marked `(no window id)`, and SHALL NOT tell the user to copy a listed window number into `--window` with `--profile`. Without `--profile`, `windowIDs` is nil and the listing and advice are unchanged. The system SHALL NOT silently select the first match.

#### Scenario: Multiple windows match URL substring

- **WHEN** Safari has three windows showing `https://web.plaud.ai/file/a`, `https://web.plaud.ai/file/b`, and `https://github.com/`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL throw `ambiguousWindowMatch` with `pattern: "plaud"` and `matches` containing both plaud window indices, tab indices and URLs
- **AND** the error description SHALL contain both `https://web.plaud.ai/file/a` and `https://web.plaud.ai/file/b`
- **AND** the system SHALL NOT perform any keystroke or window raise

#### Scenario: Ambiguity under --profile names window ids

- **WHEN** Safari window 1 belongs to profile `Home` and windows 2 and 3 (ids 303 and 404) to profile `Work`, and window 2's tab 2 and window 3's tab 1 show `https://web.plaud.ai/file/a` and `https://web.plaud.ai/file/b`
- **AND** user runs `safari-browser js --url plaud --profile Work "1"`
- **THEN** the system SHALL throw `ambiguousWindowMatch` whose description lists `[window 2 tab 2 (window id 303)]` and `[window 3 tab 1 (window id 404)]`
- **AND** the description SHALL advise `--window-id W --tab-in-window M` and SHALL NOT advise copying a listed window number into `--window N` with `--profile`

#### Scenario: Specific substring resolves ambiguity

- **WHEN** Safari has three windows as above
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url "plaud.ai/file/a"`
- **THEN** the system SHALL resolve to the window showing `https://web.plaud.ai/file/a` unambiguously
- **AND** SHALL proceed with the upload

---
### Requirement: Tab auto-switch before keystroke dispatch

When the resolution names a tab, `pdf` and the native `upload` paths SHALL bring it forward before the menu is used and before the file dialog opens: one AppleScript names the window and the tab as "Window-level commands act on the window they resolved" requires, runs that requirement's URL check when the tab was found by its URL, and makes the tab the window's current tab when it is not (`set current tab of window id <id> to tab <t> of window id <id>`). A tab that is already current is checked and left as it is. `pdf` SHALL do this inside the script that brings the window forward. `upload` SHALL do it in one AppleScript before it opens the file dialog, and SHALL then read the page in that tab, in a script that first makes the three checks of a step in a named tab ("Window-level commands act on the window they resolved"): the tab is still there, it is still the window's current tab, and, when it was found by its URL, it still passes the URL check. When the tab is gone the upload SHALL stop with a document-not-found error; when another tab has become current, or the URL check fails, it SHALL stop with a target-changed error. Either way no file dialog is opened. The worker of the upload SHALL then make the same checks once more in its first Safari block, before it raises the window or touches the page (file-upload). It SHALL NOT make a tab current. `close` and `screenshot` SHALL NOT switch tabs. The tab switch SHALL be classified as a passively interfering side effect transitively authorized by the `--native` or `--allow-hid` opt-in flag.

**Concurrent modification window** (#26 verify P1-3, safari-browser#353): the native-path workflow still spans several AppleScript runs: the resolver's enumeration, the tab switch of `upload`, its read that checks the target exists, and the script that uses the dialog. Safari's windows can change between them. Because every run after the resolution names the window by its id, a window that closed fails the command with a document-not-found error, and a window that moved in the window order is still the one acted on. A window that has fewer tabs than the position the resolution named fails the command with a document-not-found error, for every target that names a tab. A tab that moved inside its window, or whose position another tab took, is caught only for a tab found by its URL; a tab named by its position is not.

#### Scenario: Target URL in background tab of a window

- **WHEN** Safari window 1 has three tabs: `https://github.com/` (current), `https://web.plaud.ai/` (background), `https://news.ycombinator.com/` (background)
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL switch window 1's current tab to the plaud tab
- **AND** SHALL raise window 1 to the front
- **AND** SHALL use the file dialog in the now-active plaud tab

#### Scenario: Target URL already in current tab

- **WHEN** Safari window 1's current tab is already `https://web.plaud.ai/`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL check the tab's URL and SHALL NOT make any tab current
- **AND** SHALL proceed to raise the window and open the file dialog

#### Scenario: close does not switch tabs

- **WHEN** user runs `safari-browser close --url work.example/a2` and that tab is a background tab of its window
- **THEN** no AppleScript of the command makes another tab current

##### Example: tab switch scripts

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Target | What happens to the tab before the menu or the file dialog |
| --- | --- | --- |
| `upload --native "input" f.txt --url work.example/a2` | background tab 2 of window id 5822 | one AppleScript: the URL check on `tab 2 of window id 5822`, then that tab is made current |
| `upload --native "input" f.txt --url work.example/a1` | current tab 1 of window id 5822 | one AppleScript: the URL check on `tab 1 of window id 5822`; no tab is made current |
| `upload --native "input" f.txt --window-id 5822 --tab-in-window 2` | background tab 2 of window id 5822 | one AppleScript, without a URL check; tab 2 is made current |
| `upload --native "input" f.txt --window 2` | window id 5822, no tab named | no AppleScript for this |
| `upload --native "input" f.txt --url work.example/a2`, when tab 1 is made current again after that AppleScript | tab 2 of window id 5822 | the upload stops with a target-changed error; the file input is not clicked |
| `upload --native "input" f.txt --url work.example/a2`, when tab 2 shows another URL after that AppleScript | tab 2 of window id 5822 | the upload stops with a target-changed error at the read; the file input is not clicked |
| `upload --native "input" f.txt --url work.example/a2`, when tab 2 shows another URL between the read and the worker | tab 2 of window id 5822 | the worker stops the upload with a target-changed error; the file input is not clicked |
| `upload --native "input" f.txt --url work.example/a2`, when tab 2 is closed after that AppleScript and window id 5822 has one tab left | tab 2 of window id 5822 | the upload stops at the read with a document-not-found error whose pattern begins `window id 5822 tab 2`; the file input is not clicked |
| `pdf --allow-hid --url work.example/a2 out.pdf` | background tab 2 of window id 5822 | inside the export script, before the window is raised: the URL check, then tab 2 is made current |
| `pdf --allow-hid --window-id 5822 --tab-in-window 2 out.pdf`, when window id 5822 has one tab by the time the export script runs | tab 2 of window id 5822 | the script stops with error number 9003 before any tab is made current or the window is raised; the miss names `window id 5822 tab 2` |
| `pdf --allow-hid --url work.example/a1 out.pdf` | current tab 1 of window id 5822 | inside the export script: the URL check; no tab is made current |
| `close --url work.example/a2` | background tab 2 of window id 5822 | nothing; `close` makes no tab current |

---
### Requirement: WindowOnlyTargetOptions removal

The system SHALL expose a single `TargetOptions` parser struct to all subcommands, including those previously restricted to `WindowOnlyTargetOptions`. The `WindowOnlyTargetOptions` struct SHALL be removed. Commands that were previously window-only (`close`, `screenshot`, `pdf`, `upload --native`, `upload --allow-hid`) SHALL accept the full four-flag targeting surface through `TargetOptions` and resolve through the native path resolver.

#### Scenario: close command accepts --url

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/`
- **AND** user runs `safari-browser close --url plaud`
- **THEN** the system SHALL resolve `--url plaud` to the plaud tab and its window
- **AND** SHALL close that tab and no other tab
- **AND** SHALL NOT reject the invocation with "WindowOnly only supports --window"

#### Scenario: pdf command accepts --document

- **WHEN** Safari has two documents across two windows
- **AND** user runs `safari-browser pdf --document 2 --allow-hid /tmp/page.pdf`
- **THEN** the system SHALL resolve document 2 to its owning window
- **AND** SHALL raise that window and export through its panel

##### Example: close with each targeting flag

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Tab closed |
| --- | --- |
| `close --url work.example/a2` | tab 2 of window id 5822 |
| `close --document 4` | tab 1 of window id 5822 |
| `close --tab 6` | tab 1 of window id 6933 |
| `close --window 3` | the current tab of window id 6933 |
| `close --window-id 4711 --tab-in-window 3` | tab 3 of window id 4711 |

---
### Requirement: Backward compatibility with existing scripts

The system SHALL NOT change behavior for invocations that omit all target flags, beyond switching the default read-only query from `current tab of front window` to `document 1`. In single-window Safari usage, `document 1` MUST be equivalent to `current tab of front window`, so existing scripts that assume the legacy target SHALL continue to work without modification. There are two exceptions; and `open` refuses `--new-tab` together with `--new-window`, with any number of windows (navigation). With several windows open, such an invocation is refused, and with any number it fails when Safari does not say which windows it has (see "Several windows need a target", #287). The other is a command that changes a page and runs after `open` or `tab new` put a page behind the one in front: it names no tab and fails, because it would act on the page of the person (non-interference, "What the person is looking at stays", #494). A command that only reads still runs there, but it reads the page in front and not the one that was opened, and says so on stderr. A person who sets a preferred profile asks for another change (capability `preferred-profile`, #554): a command without `--profile` then acts as if it had been given that one. When invocations supply `--url`, `--window`, `--tab`, or `--document`, the commands that act on a window SHALL use the native path resolver to map the target to a window. Those that use a dialog of Safari (`pdf`, and `upload` with `--native` or `--allow-hid`) SHALL then switch the tab when needed, raise that resolved window and use its dialog (`pdf` with keys, `upload` without, #101); `close` and `screenshot` SHALL act on it where it is.

#### Scenario: Single-window default targeting matches legacy

- **WHEN** Safari has exactly one window with one tab
- **AND** user runs `safari-browser get url` without any target flag
- **THEN** the returned URL MUST equal the URL of `current tab of front window`

#### Scenario: Commands with a dialog keep the front window when no flag is given

- **WHEN** user runs `safari-browser upload --native <input> <file>` without any target flag and one window is open
- **THEN** the file dialog is opened in the window that is in front when the command starts
- **AND** SHALL NOT be redirected to a non-focused document

#### Scenario: Commands with a dialog resolve the target when a flag is given

- **WHEN** user runs `safari-browser upload --native <input> <file> --url plaud` and Safari has a plaud window that is not the front window
- **THEN** the system SHALL resolve the plaud window
- **AND** SHALL raise that window (switching tab if the plaud document is in a background tab of that window)
- **AND** SHALL open the file dialog in that window, which is in front now

##### Example: close sends no keys

- **GIVEN** window 101 in front, and window 202 behind it
- **WHEN** `close` names the second tab of window 101 or the current tab of window 202
- **THEN** that tab is closed, and no script activates Safari, raises a window or changes a current tab

---
### Requirement: Composite targeting flag --tab-in-window

The CLI SHALL accept a new flag `--tab-in-window N` (1-indexed) that selects a specific tab within a Safari window. This flag SHALL be valid only when paired with `--window M` or `--window-id W`; supplying `--tab-in-window` without either SHALL produce a validation error before any AppleScript executes.

When both `--window M` and `--tab-in-window N` are supplied, the resolver SHALL target the Nth tab of the Mth window as enumerated by `tabs of windows`; with `--window-id W` it SHALL target `tab N of window id W`. This provides a structured addressing mechanism for tabs that share an identical URL and cannot be disambiguated through `--url <substring>`.

`--tab-in-window` SHALL be mutually exclusive with `--url`, `--tab`, and `--document` (the existing exclusivity contract extends to this new flag).

#### Scenario: --tab-in-window requires --window

- **WHEN** user runs `safari-browser get url --tab-in-window 2` without supplying `--window`
- **THEN** the CLI SHALL exit with a validation error stating that `--tab-in-window` requires `--window`
- **AND** no AppleScript SHALL execute

#### Scenario: --window + --tab-in-window resolves correctly

- **WHEN** Safari has window 1 with three tabs (`a`, `b`, `c` in order) and user runs `safari-browser get url --window 1 --tab-in-window 2`
- **THEN** the command SHALL return the URL of tab `b`

#### Scenario: Disambiguate same-URL tabs via composite flag

- **WHEN** window 1 contains two tabs both at `https://web.plaud.ai/` (tab indices 1 and 2)
- **AND** user runs `safari-browser click "button.upload" --window 1 --tab-in-window 2`
- **THEN** the command SHALL act on the second tab specifically
- **AND** the first tab SHALL remain unaffected

---
### Requirement: First-match opt-in flag

The CLI SHALL accept a flag `--first-match` that, when combined with any URL-matching flag (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`), permits the resolver to select the first matching tab when multiple tabs match, rather than failing with `ambiguousWindowMatch`. When `--first-match` is active and multiple matches exist, the command SHALL emit a stderr warning enumerating every match and indicating which was selected. Without `--first-match`, all path-independent targeted commands (both read-path and native-path) SHALL fail-closed on multi-match per the unified fail-closed policy.

The `--first-match` flag supplied without any URL-matching flag SHALL be accepted as a no-op (not an error), for forward compatibility with scripts that supply the flag unconditionally.

#### Scenario: --first-match selects deterministically with --url

- **WHEN** Safari has two tabs matching `--url plaud`
- **AND** user runs `safari-browser js --url plaud --first-match "document.title"`
- **THEN** the command SHALL select the tab with the lower `(window, tab-in-window)` ordering
- **AND** SHALL emit a stderr warning listing both matches and indicating which was chosen

#### Scenario: --first-match applies to --url-endswith

- **WHEN** Safari has two tabs both ending with `/play`
- **AND** user runs `safari-browser js --url-endswith /play --first-match "document.title"`
- **THEN** the command SHALL select the tab with the lower `(window, tab-in-window)` ordering
- **AND** SHALL emit a stderr warning listing both matches

#### Scenario: --first-match applies to --url-regex

- **WHEN** Safari has two tabs matching regex `lesson/[a-f0-9-]+$`
- **AND** user runs `safari-browser js --url-regex "lesson/[a-f0-9-]+$" --first-match "document.title"`
- **THEN** the command SHALL select the tab with the lower `(window, tab-in-window)` ordering
- **AND** SHALL emit a stderr warning listing both matches

#### Scenario: Without --first-match multi-match still fails

- **WHEN** the same two matching tabs exist and user runs `safari-browser js --url plaud "document.title"` (no `--first-match`)
- **THEN** the command SHALL exit with `ambiguousWindowMatch` listing both matches

#### Scenario: --first-match without any URL flag is a no-op

- **WHEN** user runs `safari-browser js --first-match "1 + 1"` (no URL-matching flag)
- **THEN** the command SHALL NOT fail validation
- **AND** SHALL execute against the default target (`document 1`)


<!-- @trace
source: url-matching-pipeline
updated: 2026-04-24
code:
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonDispatch.swift
  - Sources/SafariBrowser/Commands/CookiesCommand.swift
  - Tests/SafariBrowserTests/SafariBridgeTargetTests.swift
  - Sources/SafariBrowser/Commands/MouseCommand.swift
  - Sources/SafariBrowser/Commands/OpenCommand.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/PressCommand.swift
  - Sources/SafariBrowser/Commands/WaitCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/UrlMatcher.swift
  - Tests/SafariBrowserTests/WindowIndexResolverTests.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/SaveImageCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonRouter.swift
  - Tests/SafariBrowserTests/FirstMatchTests.swift
  - Sources/SafariBrowser/Commands/PdfCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Tests/SafariBrowserTests/ResolverConvergenceTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/Commands/FindCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - CHANGELOG.md
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/ReloadCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/TargetOptions.swift
  - Sources/SafariBrowser/Commands/StorageCommand.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
  - Sources/SafariBrowser/Commands/ScrollCommand.swift
  - Tests/SafariBrowserTests/ResolveNativeTargetPlumbingTests.swift
  - Sources/SafariBrowser/Commands/BackCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/ForwardCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Sources/SafariBrowser/Commands/SetCommand.swift
  - Sources/SafariBrowser/Commands/ErrorsCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonServeLoop.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Tests/SafariBrowserTests/DaemonAppleScriptHandlerTests.swift
  - Tests/Fixtures/save-image-test.html
  - Sources/SafariBrowser/Commands/CloseCommand.swift
  - Tests/SafariBrowserTests/UrlMatcherTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/Issue28RegressionTests.swift
  - Tests/SafariBrowserTests/TargetOptionsTests.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Tests/e2e-test.sh
-->

---
### Requirement: Replace-tab opt-in flag for open

The CLI SHALL accept a new flag `--replace-tab` on the `open` subcommand that forces the legacy behavior: navigate the front window's current tab to the requested URL via `do JavaScript window.location.href=...`, ignoring any existing tab that already has that URL.

Without `--replace-tab`, the default behavior of `open` SHALL be focus-existing (see `navigation` spec). `--replace-tab` SHALL be mutually exclusive with `--new-tab` and `--new-window`.

#### Scenario: --replace-tab navigates front tab

- **WHEN** Safari has an existing tab at `https://web.plaud.ai/` in a background window and user runs `safari-browser open --replace-tab https://web.plaud.ai/`
- **THEN** the current tab of the front window SHALL be navigated to `https://web.plaud.ai/`
- **AND** the existing background tab SHALL NOT be focused or raised

#### Scenario: --replace-tab conflicts with --new-tab

- **WHEN** user runs `safari-browser open --replace-tab --new-tab https://example.com`
- **THEN** the CLI SHALL exit with a validation error stating that `--replace-tab`, `--new-tab`, and `--new-window` are mutually exclusive


<!-- @trace
source: tab-targeting-v2
updated: 2026-04-18
code:
-->

---
### Requirement: --tab alias deprecation

The existing `--tab N` flag, which currently aliases to `--document N` (selecting the Nth document in the document collection), SHALL emit a stderr deprecation warning on every invocation when used. The warning text SHALL indicate that the flag will be removed in a later major version (v3.0.0 still has it) and suggest the replacement: use `--document N` to preserve current semantics, or `--tab-in-window N --window M` for window-scoped tab addressing.

When the daemon runs a whole script (`script-exec`, "Daemon-routed execution when available"), its answer SHALL have the warning for an exec-level `--tab N` once for the request, not once for each step that uses that target.

The flag SHALL continue to accept its current semantics during the deprecation period to preserve script compatibility.

#### Scenario: --tab emits deprecation warning

- **WHEN** user runs `safari-browser get url --tab 2`
- **THEN** stderr SHALL contain a deprecation warning mentioning the removal in a later major version, `--document`, and `--tab-in-window` as replacements
- **AND** the command SHALL still resolve `--tab 2` to the 2nd document and execute normally

#### Scenario: --tab warning does not pollute stdout

- **WHEN** a script parses stdout from `safari-browser get url --tab 2`
- **THEN** stdout SHALL contain only the URL value, not the deprecation warning
- **AND** the warning SHALL appear only on stderr

#### Scenario: exec --tab in the daemon

- **WHEN** `exec --tab N` sends a script to the daemon
- **THEN** the answer of the daemon SHALL have one warning, whatever number of steps use the target

##### Example: three steps

| Flags of `exec` | Steps | Warnings in the answer |
| --------------- | ----- | ---------------------- |
| `--tab 2` | three times `get url` | 1 |
| `--document 2` | three times `get url` | 0 |

---
### Requirement: Unified urlContains fail-closed policy

All target-resolution paths in safari-browser SHALL apply fail-closed semantics when a URL-matching flag admits more than one tab, regardless of matcher kind (`contains`, `exact`, `endsWith`, `regex`). The implementation SHALL enumerate all tabs, apply `UrlMatcher.matches` to each URL, count matches, and throw `ambiguousWindowMatch` with the full match list when count > 1. The `.exact` matcher case SHALL hold the same fail-closed contract even though URL equality in practice yields at most one match — duplicate tabs with identical URLs are legal in Safari and MUST be handled uniformly.

The policy SHALL hold regardless of which subcommand (`js`, `open`, `get`, `wait`, `storage`, `snapshot`, `upload`, `close`, etc.) invokes resolution. Exception: when `--first-match` is supplied, the command SHALL select the first match with a stderr warning; the steps of a daemon `exec.runScript` request select it without writing that warning (#220).

The policy applies to every resolution. A step of one daemon `exec.runScript` request that reuses the position resolved earlier in that request, after a check that the position still shows the address it showed when it was resolved, makes no resolution and so does not count matches again (Requirement: Shared target resolution in `script-exec`); the first resolution of the run, and every resolution after a failed check, applies the policy in full.

#### Scenario: js command fails closed on multi-match --url

- **WHEN** Safari has two tabs matching `--url plaud` and user runs `safari-browser js --url plaud "1 + 1"`
- **THEN** the command SHALL exit with `ambiguousWindowMatch`
- **AND** SHALL NOT execute the JavaScript on either tab

#### Scenario: js command fails closed on multi-match --url-endswith

- **WHEN** Safari has two tabs whose URLs both end with `/play` and user runs `safari-browser js --url-endswith /play "1 + 1"`
- **THEN** the command SHALL exit with `ambiguousWindowMatch`
- **AND** SHALL NOT execute the JavaScript on either tab

#### Scenario: js command fails closed on duplicate --url-exact

- **WHEN** Safari has two tabs whose URLs are both exactly `https://example.com/` and user runs `safari-browser js --url-exact "https://example.com/" "1 + 1"`
- **THEN** the command SHALL exit with `ambiguousWindowMatch`
- **AND** SHALL NOT execute the JavaScript on either tab

#### Scenario: open command fails closed on multi-match --url

- **WHEN** Safari has two tabs matching `--url plaud` and user runs `safari-browser open --url plaud https://plaud.ai/new`
- **THEN** the command SHALL exit with `ambiguousWindowMatch`
- **AND** SHALL NOT navigate either matching tab

#### Scenario: get url fails closed on multi-match --url

- **WHEN** Safari has two tabs matching `--url plaud` and user runs `safari-browser get url --url plaud`
- **THEN** the command SHALL exit with `ambiguousWindowMatch`
- **AND** stdout SHALL be empty

#### Scenario: the first resolution of an exec run applies the policy

- **WHEN** Safari has two tabs matching `--url plaud` and a daemon exec run with `--url plaud` reaches its first step that needs the target
- **THEN** that resolution SHALL fail with `ambiguousWindowMatch`
- **AND** no step SHALL dispatch against either tab

#### Scenario: an exec step after the address of the position changed

- **WHEN** the position an exec run resolved shows another address before a later step, and two tabs match the pattern by then
- **THEN** that step SHALL fail with `ambiguousWindowMatch` and SHALL NOT dispatch against either tab

##### Example: a js step after another tab took the position

- **GIVEN** an exec run that resolved `--url target.example` to tab 2 with `https://target.example/a`
- **WHEN** tab 1 closes and tab 2 is then a tab with `https://target.example/b`
- **THEN** the next `js` step fails with `ambiguousWindowMatch`, and no JavaScript runs in either tab

---
### Requirement: UrlMatcher sum-type encapsulates URL matching modes

The system SHALL expose a `UrlMatcher` value type as a sum-type with exactly four cases: `contains(String)`, `exact(String)`, `endsWith(String)`, and `regex(NSRegularExpression)`. The type SHALL conform to `Sendable` and `Equatable`. The type SHALL expose a pure matching function `matches(_ url: String) -> Bool` that returns true when the matcher admits the given URL string. The matching function SHALL NOT perform URL canonicalization (no trailing-slash handling, no percent-encoding normalization, no host case folding) — it operates on the raw string as Safari returns it from `URL of tab`.

#### Scenario: contains matches when pattern is substring

- **WHEN** `UrlMatcher.contains("plaud").matches("https://web.plaud.ai/")` is evaluated
- **THEN** the result SHALL be `true`

#### Scenario: exact requires full string equality

- **WHEN** `UrlMatcher.exact("https://web.plaud.ai/").matches("https://web.plaud.ai")` is evaluated (trailing slash differs)
- **THEN** the result SHALL be `false`

##### Example: exact boundary cases

| Input URL | Matcher | Expected |
| --------- | ------- | -------- |
| `https://example.com/` | `.exact("https://example.com/")` | `true` |
| `https://example.com/` | `.exact("https://example.com")` | `false` (trailing slash differs) |
| `https://example.com/?q=1` | `.exact("https://example.com/")` | `false` (query differs) |
| `https://Example.com/` | `.exact("https://example.com/")` | `false` (host case differs) |

#### Scenario: endsWith matches when URL ends with suffix

- **WHEN** `UrlMatcher.endsWith("/play").matches("https://vod.edupsy.tw/course/a/lesson/b/video/c/auth/d/play")` is evaluated
- **THEN** the result SHALL be `true`

#### Scenario: endsWith returns false when suffix not at end

- **WHEN** `UrlMatcher.endsWith("/play").matches("https://example.com/play/next")` is evaluated
- **THEN** the result SHALL be `false`

#### Scenario: regex uses unanchored matching by default

- **WHEN** `UrlMatcher.regex(NSRegularExpression(pattern: "plaud", options: [])).matches("https://web.plaud.ai/")` is evaluated
- **THEN** the result SHALL be `true` because the unanchored pattern admits the substring

#### Scenario: regex respects explicit anchors

- **WHEN** `UrlMatcher.regex(NSRegularExpression(pattern: "^https://plaud\\.ai/$", options: [])).matches("https://web.plaud.ai/")` is evaluated
- **THEN** the result SHALL be `false` because the anchored pattern requires exact string match


<!-- @trace
source: url-matching-pipeline
updated: 2026-04-24
code:
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonDispatch.swift
  - Sources/SafariBrowser/Commands/CookiesCommand.swift
  - Tests/SafariBrowserTests/SafariBridgeTargetTests.swift
  - Sources/SafariBrowser/Commands/MouseCommand.swift
  - Sources/SafariBrowser/Commands/OpenCommand.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/PressCommand.swift
  - Sources/SafariBrowser/Commands/WaitCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/UrlMatcher.swift
  - Tests/SafariBrowserTests/WindowIndexResolverTests.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/SaveImageCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonRouter.swift
  - Tests/SafariBrowserTests/FirstMatchTests.swift
  - Sources/SafariBrowser/Commands/PdfCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Tests/SafariBrowserTests/ResolverConvergenceTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/Commands/FindCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - CHANGELOG.md
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/ReloadCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/TargetOptions.swift
  - Sources/SafariBrowser/Commands/StorageCommand.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
  - Sources/SafariBrowser/Commands/ScrollCommand.swift
  - Tests/SafariBrowserTests/ResolveNativeTargetPlumbingTests.swift
  - Sources/SafariBrowser/Commands/BackCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/ForwardCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Sources/SafariBrowser/Commands/SetCommand.swift
  - Sources/SafariBrowser/Commands/ErrorsCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonServeLoop.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Tests/SafariBrowserTests/DaemonAppleScriptHandlerTests.swift
  - Tests/Fixtures/save-image-test.html
  - Sources/SafariBrowser/Commands/CloseCommand.swift
  - Tests/SafariBrowserTests/UrlMatcherTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/Issue28RegressionTests.swift
  - Tests/SafariBrowserTests/TargetOptionsTests.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Tests/e2e-test.sh
-->

---
### Requirement: Precise URL matching CLI flags

The CLI SHALL accept three additional URL-targeting flags as peers of `--url`: `--url-exact <url>`, `--url-endswith <suffix>`, and `--url-regex <pattern>`. The four URL flags (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) SHALL be mutually exclusive with each other. Each flag SHALL map to the corresponding `UrlMatcher` case:

| CLI flag | UrlMatcher case |
| -------- | --------------- |
| `--url <substring>` | `.contains(substring)` |
| `--url-exact <url>` | `.exact(url)` |
| `--url-endswith <suffix>` | `.endsWith(suffix)` |
| `--url-regex <pattern>` | `.regex(compiled_pattern)` |

The `--url-regex <pattern>` flag SHALL compile the pattern as `NSRegularExpression` with default options (case-sensitive, unanchored). If compilation fails, the command SHALL reject the invocation with a validation error before executing any Safari operation. The validation error SHALL include the underlying `NSRegularExpression` error description.

The `--url-endswith ""` invocation (empty suffix) SHALL be rejected with a validation error stating that an empty suffix expresses no intent.

#### Scenario: url-exact matches unique tab in hierarchical URL set

- **WHEN** Safari has two tabs whose URLs are `https://x/lesson/1` and `https://x/lesson/1/play`
- **AND** user runs `safari-browser get url --url-exact "https://x/lesson/1"`
- **THEN** the command SHALL resolve to the first tab and print `https://x/lesson/1`
- **AND** SHALL NOT match the prefix-parent tab

#### Scenario: url-endswith disambiguates hierarchical URLs by suffix

- **WHEN** Safari has two tabs whose URLs are `https://x/lesson/1` and `https://x/lesson/1/play`
- **AND** user runs `safari-browser get url --url-endswith "/lesson/1"`
- **THEN** the command SHALL resolve to the first tab and print `https://x/lesson/1`

#### Scenario: url-regex rejects invalid pattern at validation time

- **WHEN** user runs `safari-browser get url --url-regex "["` (unbalanced bracket)
- **THEN** the system SHALL print a validation error identifying the compile failure
- **AND** SHALL exit with non-zero status before invoking any Safari operation

#### Scenario: Multiple URL flags rejected as mutually exclusive

- **WHEN** user runs `safari-browser get url --url plaud --url-endswith /play`
- **THEN** the system SHALL print a validation error listing the conflicting URL flags
- **AND** SHALL exit with non-zero status before invoking any Safari operation

#### Scenario: Empty endsWith suffix rejected

- **WHEN** user runs `safari-browser get url --url-endswith ""`
- **THEN** the system SHALL print a validation error stating that `--url-endswith` requires a non-empty suffix
- **AND** SHALL exit with non-zero status before invoking any Safari operation


<!-- @trace
source: url-matching-pipeline
updated: 2026-04-24
code:
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonDispatch.swift
  - Sources/SafariBrowser/Commands/CookiesCommand.swift
  - Tests/SafariBrowserTests/SafariBridgeTargetTests.swift
  - Sources/SafariBrowser/Commands/MouseCommand.swift
  - Sources/SafariBrowser/Commands/OpenCommand.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/PressCommand.swift
  - Sources/SafariBrowser/Commands/WaitCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/UrlMatcher.swift
  - Tests/SafariBrowserTests/WindowIndexResolverTests.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/SaveImageCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonRouter.swift
  - Tests/SafariBrowserTests/FirstMatchTests.swift
  - Sources/SafariBrowser/Commands/PdfCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Tests/SafariBrowserTests/ResolverConvergenceTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/Commands/FindCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - CHANGELOG.md
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/ReloadCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/TargetOptions.swift
  - Sources/SafariBrowser/Commands/StorageCommand.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
  - Sources/SafariBrowser/Commands/ScrollCommand.swift
  - Tests/SafariBrowserTests/ResolveNativeTargetPlumbingTests.swift
  - Sources/SafariBrowser/Commands/BackCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/ForwardCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Sources/SafariBrowser/Commands/SetCommand.swift
  - Sources/SafariBrowser/Commands/ErrorsCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonServeLoop.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Tests/SafariBrowserTests/DaemonAppleScriptHandlerTests.swift
  - Tests/Fixtures/save-image-test.html
  - Sources/SafariBrowser/Commands/CloseCommand.swift
  - Tests/SafariBrowserTests/UrlMatcherTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/Issue28RegressionTests.swift
  - Tests/SafariBrowserTests/TargetOptionsTests.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Tests/e2e-test.sh
-->

---
### Requirement: First-match flag propagates through read-path resolver

The system SHALL propagate the `--first-match` intent from `TargetOptions` through the read-path resolver chain so that every read-path subcommand (`js`, `get`, `snapshot`, `storage`, `wait`, `click`, `fill`, `upload --js`) honors `--first-match` semantics identically to native-path subcommands (`close`, `screenshot`, `pdf`, `upload --native`). Specifically:

- `SafariBridge.resolveToAppleScript(_:firstMatch:warnWriter:)` SHALL accept `firstMatch: Bool` (default `false`) and `warnWriter: ((String) -> Void)?` (default `nil`), and SHALL forward both parameters to `resolveNativeTarget` when the target case requires resolver enumeration.
- All read-path bridge entry points that dispatch through `resolveToAppleScript` (including `doJavaScript`, `doJavaScriptLarge`, `getCurrentURL`, `getCurrentTitle`, and any future read-path entry point) SHALL expose matching `firstMatch` / `warnWriter` parameters with the same defaults.
- Every command that composes `@OptionGroup var target: TargetOptions` SHALL read `target.firstMatch` at run time and pass it to the bridge entry point it invokes.

The system SHALL expose a helper on `TargetOptions` that produces a `(target: TargetDocument, firstMatch: Bool, warnWriter: (String) -> Void)` tuple so command wiring is uniform across the read-path surface.

#### Scenario: js command honors --first-match against multi-match URL

- **WHEN** Safari has two tabs whose URLs both contain `lesson/7baa5578`
- **AND** user runs `safari-browser js --url "lesson/7baa5578" --first-match "document.title"`
- **THEN** the command SHALL select the tab with the lower `(window, tab-in-window)` ordering
- **AND** SHALL print the selected tab's `document.title` to stdout
- **AND** SHALL emit a stderr warning listing every matching tab and naming the selected one
- **AND** SHALL exit with status `0`

#### Scenario: get url command honors --first-match against multi-match URL

- **WHEN** Safari has two tabs whose URLs both contain `plaud`
- **AND** user runs `safari-browser get url --url plaud --first-match`
- **THEN** the command SHALL print the URL of the first matching tab to stdout
- **AND** SHALL emit a stderr warning listing every match
- **AND** SHALL exit with status `0`

#### Scenario: snapshot command honors --first-match against multi-match URL

- **WHEN** Safari has two tabs whose URLs both contain `plaud`
- **AND** user runs `safari-browser snapshot --url plaud --first-match`
- **THEN** the command SHALL produce the snapshot of the first matching tab
- **AND** SHALL emit a stderr warning listing every match
- **AND** SHALL exit with status `0`

<!-- @trace
source: url-matching-pipeline
updated: 2026-04-24
code:
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonDispatch.swift
  - Sources/SafariBrowser/Commands/CookiesCommand.swift
  - Tests/SafariBrowserTests/SafariBridgeTargetTests.swift
  - Sources/SafariBrowser/Commands/MouseCommand.swift
  - Sources/SafariBrowser/Commands/OpenCommand.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/PressCommand.swift
  - Sources/SafariBrowser/Commands/WaitCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/UrlMatcher.swift
  - Tests/SafariBrowserTests/WindowIndexResolverTests.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/SaveImageCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonRouter.swift
  - Tests/SafariBrowserTests/FirstMatchTests.swift
  - Sources/SafariBrowser/Commands/PdfCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Tests/SafariBrowserTests/ResolverConvergenceTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/Commands/FindCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - CHANGELOG.md
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/ReloadCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/TargetOptions.swift
  - Sources/SafariBrowser/Commands/StorageCommand.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
  - Sources/SafariBrowser/Commands/ScrollCommand.swift
  - Tests/SafariBrowserTests/ResolveNativeTargetPlumbingTests.swift
  - Sources/SafariBrowser/Commands/BackCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/ForwardCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Sources/SafariBrowser/Commands/SetCommand.swift
  - Sources/SafariBrowser/Commands/ErrorsCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonServeLoop.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Tests/SafariBrowserTests/DaemonAppleScriptHandlerTests.swift
  - Tests/Fixtures/save-image-test.html
  - Sources/SafariBrowser/Commands/CloseCommand.swift
  - Tests/SafariBrowserTests/UrlMatcherTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/Issue28RegressionTests.swift
  - Tests/SafariBrowserTests/TargetOptionsTests.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Tests/e2e-test.sh
-->

---
### Requirement: URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment

A query string can be a credential: signed links keep their signature there, and an OAuth callback keeps its code or token in the query or fragment. The places below SHALL show the URL of a tab with these removed, each marked where it was:

- everything from the first `?` or `#`, followed by `?…` when a query was removed or `#…` when only a fragment was;
- the credentials of an authority (`user:pass@`), replaced by `…@` — including those of a URL that appears inside the path (`https://proxy.example/https://user:pass@host/`);
- path parameters (`;jsessionid=…`), replaced by `;…` up to the next `/`;
- the whole content of a `data:` or `javascript:` URL, shown as `data:…` / `javascript:…` (a closed pair; every other scheme is an address and keeps its path);
- whatever follows the first 200 scalars of scheme, host and path, ending in `…`.

The `?`/`#` cut SHALL NOT depend on the URL having a hierarchical form (`about:blank#x` is cut the same way), and the delimiters SHALL be found among Unicode scalars, so that a combining mark after `?` or `#` cannot hide them. The redaction SHALL be idempotent. The places are a closed list of seven, and no other place is covered on the ground that it resembles one:

1. the listing of open tabs in `documentNotFound`;
2. the candidates of `ambiguousWindowMatch`;
3. the "Target position now shows" line of `targetTabChanged`;
4. the stderr warning that `--first-match` writes, and the listing it gives when nothing matches;
5. the note that `js` writes to stderr when the code navigated the page;
6. the error `upload` raises when the page navigated away during the upload;
7. the warning `open` writes when a tab still runs the PDF it was navigated away from (#322).

The redaction SHALL be applied where the error's payload is built, because the `error` field of a daemon's log line prints the payload rather than the rendered description (its wire error is the rendered one where there is one, #379). `ambiguousWindowMatch` also redacts when it renders, which is harmless because the redaction is a fixed point. `targetTabChanged` carries its URL as a `RedactedURL`, a type that redacts what it is built from and has no string-literal conversion, so its payload cannot hold an unredacted URL; no producer passes a URL to it yet (all three pass none), so that guarantee is for the first one that does. `documentNotFound` has no such type: its strings are redacted where each of its producers builds them. Labels around the URL (such as `window 1 (window id 101) [Work]:`, tab counts, `(unknown)`) SHALL be unchanged by the redaction, except that the candidates of `ambiguousWindowMatch` gain their tab number, `[window N tab M]`, because with the query removed it is what tells two tabs of one window apart. (The listings in the closed list of the requirement "Document not found surfaces discoverable error" name each window's id under `--profile`, for a different reason: see that requirement.) The messages that list URLs (the listing of `documentNotFound`, the candidates of `ambiguousWindowMatch`, and the `--first-match` warning) SHALL say that they are shown shortened and that `safari-browser documents` prints them in full — these three messages and no others, not by analogy: the `js` note, the `upload` error, the warning of `open` and the `targetTabChanged` line carry their own wording. A hint that tells the person how to retarget SHALL NOT promise that the number in front of a listed entry is what `--document N` takes: a listing can be scoped to one window or narrowed by `--profile`, and `--document N` numbers the tabs as `safari-browser documents` does. A hint SHALL NOT speak of listed URLs, or of the coordinates of listed entries, as if there were some when the listing is empty or holds only notes (#362).

Not covered, and not by analogy: the person's own input (the `--url` pattern and the description of what was expected); the output of `documents`, `tabs` and `cloud-tabs`, which the person asks for directly; the `result` field of a daemon's log line, which has a rule of its own (persistent-daemon, "Daemon log redaction"); and the URLs of resources a command fetches or a page loads (`save-image` download errors, for example), which are a different class: what `save-image` prints of them is in the `save-image` specification (#229). A secret that is part of the path (a reset link `/reset/<token>`, a webhook path) is not recognisable as one and is shown, because the host and path are what identify a tab; only what can be recognised is removed (a query, a fragment, credentials, path parameters, a data payload). A URL parser removes ASCII tab, LF and CR from anywhere, so the redaction removes them first, and what is shown has none. Where a parser and a plain reading of the text still differ, the redaction takes the reading that removes more: a backslash or an extra slash after a scheme begins an authority for credentials. The one exception goes the other way on purpose: the authority whose path parameters are removed starts after exactly two slashes, so in `file:///app;jsessionid=SECRET/x` the first segment is path and its parameter is removed. A URL inside a path that has fewer than two slashes after its scheme (`https:user:pw@host`) is not recognised as having an authority; Safari spells its own tab URLs canonically, and an embedded one is path text.

#### Scenario: a signed URL in the not-found listing

- **WHEN** Safari has a tab at `https://cdn.example.org/f.pdf?X-Signature=SECRET` and the person runs `safari-browser get --url typo url`
- **THEN** the error lists `https://cdn.example.org/f.pdf?…`
- **AND** the string `SECRET` appears nowhere in the error, in its payload's own description, or in what a daemon prints for the error (its wire error and the `error` field of its log line)

#### Scenario: ambiguous candidates in one window

- **WHEN** two tabs of one window match `--url cdn` and their URLs differ only in their queries
- **THEN** each candidate is listed as `[window N tab M] <scheme://host/path>?…` with its own tab number
- **AND** the message says that `safari-browser documents` prints the URLs in full and that `--window N --tab-in-window M` takes the numbers listed, and that with `--profile` the `--window` number counts only that profile's windows, whatever number is listed

#### Scenario: the first-match warning

- **WHEN** `--first-match` resolves among several tabs whose URLs carry queries
- **THEN** the stderr warning lists every candidate without its query and still says which tab was chosen
- **AND** the warning says that the URLs are shown shortened, so two entries that differ only in a part that is not shown do not read as a repeated line

#### Scenario: a navigation note

- **WHEN** `js` navigates the page to `https://app.example/cb?code=SECRET#access_token=SECRET`
- **THEN** the note names `https://app.example/cb?…` and not the code or the token

#### Scenario: an upload navigated away

- **WHEN** `upload --js` finds the page at another URL after a chunk, and the two URLs are `https://app.example/a?token=SECRET` and `https://app.example/b?token=SECRET`
- **THEN** the error names `https://app.example/a?…` and `https://app.example/b?…` and not the token
- **AND** when the two look the same once redacted (the raw URLs `https://app.example/a?token=A…` and `https://app.example/a?token=B…` both become `https://app.example/a?…`), the error says that they differ in a part that is not shown

#### Scenario: open from a PDF with a signed address

- **WHEN** `open` navigates a tab that shows a PDF, and after 5 s the tab still runs that PDF
- **THEN** the warning names the address of the PDF without its query and fragment

##### Example: the query of the PDF

- **GIVEN** the tab shows `https://conf.example/p.pdf?X-Signature=SECRET#page=1`
- **WHEN** `open https://conf.example/news` leaves it there
- **THEN** the warning names `https://conf.example/p.pdf?…`, and `SECRET` is not in it

#### Scenario: credentials and non-hierarchical URLs

- **WHEN** a tab's URL is `https://user:SECRET@host.example/x` or `about:blank#SECRET`
- **THEN** it is listed as `https://…@host.example/x` and `about:blank#…`

#### Scenario: credentials of a URL inside the path, path parameters and payload URLs

- **WHEN** a tab's URL is `https://proxy.example/fetch/https://user:SECRET@host.example/x`, `https://a.example/app;jsessionid=SECRET/next` or `data:text/plain,SECRET`
- **THEN** it is listed as `https://proxy.example/fetch/https://…@host.example/x`, `https://a.example/app;…/next` and `data:…`

#### Scenario: a scheme broken up by control characters, and extra slashes

- **WHEN** a tab's URL is `da` TAB `ta:text/plain,SECRET` (an ASCII tab inside the scheme), or `https://proxy.example/fetch/https:////user:SECRET@host.example/x`
- **THEN** it is listed as `data:…` and `https://proxy.example/fetch/https:////…@host.example/x`
- **AND** the string `SECRET` appears nowhere in what the error prints, including through `targetTabChanged`'s `RedactedURL`

#### Scenario: a very long URL

- **WHEN** a tab's URL, after the other rules have been applied, has more than 200 scalars of scheme, host and path
- **THEN** the listing shows the first 199 scalars of what is left after the other rules, followed by `…`, and a query after them is still shown as `?…`

#### Scenario: a URL with nothing to remove

- **WHEN** a listed tab's URL has no query, fragment, credentials or path parameters, is not a `data:` or `javascript:` URL and is not longer than 200 scalars
- **THEN** it is shown exactly as it is

#### Scenario: a delimiter followed by a combining mark

- **WHEN** a tab's URL contains `?` followed by U+0301 and then a query
- **THEN** the query is still removed

---
### Requirement: Target a window by its stable id

The system SHALL accept a global `--window-id <id>` flag on every subcommand that composes the shared targeting options. The value SHALL be a positive integer naming a Safari window by its AppleScript `id of window`, which does not change while the window exists. Without `--tab-in-window`, the target SHALL be the current tab of that window: `js`, `wait` and `save-pdf` SHALL read its index once at command start and fail if a different tab becomes current (the same check `--window <n>` has); other commands SHALL address it as `document of window id <id>`, that window's current tab at each Apple event, with or without `--profile`. With `--tab-in-window <m>`, the target SHALL be the `m`-th tab of that window, referenced as `tab m of window id <id>`; `js`, `wait` and `save-pdf` SHALL check that it exists before running anything.

`--window-id` SHALL be mutually exclusive with `--window`, `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab` and `--document`; a combination SHALL be rejected with a validation error before Safari is contacted. `--tab-in-window` SHALL be accepted with either `--window` or `--window-id`. When `--profile <name>` is also given, the window SHALL belong to that profile; otherwise the command SHALL fail without acting. When no window has the given id, or the window has no tab `m`, the command SHALL fail with a document-not-found error and SHALL NOT fall back to the front window or to any other window; without `--profile` the error for a missing window SHALL list no window's tabs, the error for a missing tab SHALL list no other window's tabs, and both SHALL point at the window ids rather than at `--window <n>`. When the profile check fails, the error SHALL list only the windows of the requested profile, and when that profile has no window open it SHALL list none. A value below 1 SHALL be rejected with a validation error. `close`, `screenshot`, `pdf`, and `upload` with `--native` or `--allow-hid` SHALL find the window by its id and SHALL act on it by that id, as "Window-level commands act on the window they resolved" requires. This list of commands is closed. `documents` lists every tab and `wait <ms>` / `wait --jitter` read no tab: they accept the flag and do not use it, as they do `--window <n>`.

#### Scenario: Current tab of a window by id

- **WHEN** user runs `safari-browser get url --window-id 4711`
- **AND** Safari has a window whose id is 4711 and whose current tab shows `https://example.com/a`
- **THEN** the command prints `https://example.com/a`

##### Example: upload without a flag

- **GIVEN** window 202 behind window 101
- **WHEN** `upload <selector> <file> --window-id 202` runs without `--native` and `--allow-hid`
- **THEN** its JavaScript runs in window 202

#### Scenario: A tab of a window by id

- **WHEN** user runs `safari-browser js --window-id 4711 --tab-in-window 2 "document.title"`
- **THEN** the script runs in `tab 2 of window id 4711`
- **AND** a change of window order between resolution and execution does not redirect it

#### Scenario: Window id that does not exist

- **WHEN** user runs `safari-browser get url --window-id 9999`
- **AND** no Safari window has the id 9999
- **THEN** the command fails with a document-not-found error
- **AND** no JavaScript runs in any tab and no tab or window is changed

#### Scenario: Tab that does not exist in a window named by id

- **WHEN** user runs `safari-browser js --window-id 4711 --tab-in-window 9 "1"`
- **AND** window 4711 has three tabs
- **THEN** the command fails with a document-not-found error
- **AND** the script runs in no tab

#### Scenario: Window id outside the requested profile

- **WHEN** user runs `safari-browser get url --window-id 4711 --profile Work`
- **AND** window 4711 belongs to the profile `Personal`
- **THEN** the command fails without reading the window

#### Scenario: Window id with a profile that has no window open

- **WHEN** user runs `safari-browser get url --window-id 4711 --profile Work`
- **AND** no window of the profile `Work` is open
- **THEN** the command fails with a document-not-found error
- **AND** the error lists no tab URL of any other profile

#### Scenario: Window id combined with another targeting flag

- **WHEN** user runs `safari-browser get url --window-id 4711 --window 1`
- **THEN** the system rejects the invocation with a validation error naming both flags

#### Scenario: Window id below one

- **WHEN** user runs `safari-browser get url --window-id 0`
- **THEN** the system rejects the invocation with a validation error

#### Scenario: Window id in an exec script

- **WHEN** user runs `safari-browser exec --window-id 4711` with a script whose steps read the page
- **THEN** every step targets the current tab of window 4711 in the in-process path and in the subprocess path alike

#### Scenario: A window-level command acts on the window id it was given

- **WHEN** user runs `safari-browser close --window-id 5822 --tab-in-window 2`
- **THEN** one AppleScript closes `tab 2 of window id 5822`
- **AND** no AppleScript of the command names a window by its position

##### Example: window-level commands with a window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window. Window 1 belongs to the profile `Home`, windows 2 and 3 to the profile `Work`.

| Command | Result |
| --- | --- |
| `close --window-id 5822` | the current tab of window id 5822 is closed |
| `close --window-id 5822 --tab-in-window 2` | tab 2 of window id 5822 is closed; tab 1 stays the current tab |
| `close --window-id 9999` | document-not-found; nothing is closed |
| `close --window-id 5822 --tab-in-window 9` | document-not-found; nothing is closed |
| `close --window-id 4711 --profile Work` | the command fails; nothing is closed |

---
### Requirement: Window number resolved to its id at command start

The commands in the closed list below SHALL resolve `--window <n>`, and `--window <n> --tab-in-window <m>`, to the stable id of the window that is the `n`-th window when the command starts, once, after the command's own argument checks and before any other Apple event of the command, and SHALL then address that window as `--window-id <id>` addresses it (see "Target a window by its stable id"): without `--tab-in-window`, the current tab of that window at each Apple event; with `--tab-in-window <m>`, `tab <m> of window id <id>`, where `<m>` stays a position inside that window at each Apple event (#188). No AppleScript sent after the id was read SHALL address the target window by its position; an enumeration that lists every window is not addressing the target. `--window <n>` keeps its meaning: `n` counts windows from the front, and with `--profile <name>` it counts only that profile's windows, at the moment the command starts. Nine checks SHALL be made before the pin, and so before Safari is contacted; the list is closed, and only these nine are moved or kept in front of it: (1) a `scroll` direction; (2) a `set media` scheme; (3) a `press` with no key name; (4) a `find` locator; (5) an `exec` script whose `--script` file does not exist, or that does not parse or exceeds `--max-steps`; (6) `upload`'s check that the file exists; (7) `upload`'s 10 MB limit, when it takes its JavaScript path by default (with `--js` that limit is checked at parse time); (8) `pdf`'s refusal when `--allow-hid` is absent, and its checks of the destination; (9) `screenshot`'s checks of the GUI session, of the Screen Recording permission, and of Accessibility when `--element` or `--content-only` is given. The daemon's validation of a script-run request (its envelope, its script, and whether a step's command and arguments are ones it runs in-process) also comes before the attempt the daemon makes; it belongs to script-exec and is not part of this list. `find` still makes its action check ("Action must be click or fill") and its text check ("fill action requires text argument") after its lookup has run in Safari, as it did before this requirement, which does not cover them. Checks made by ArgumentParser's `validate()` run at parse time and are not part of this rule.

Without `--profile`, the id SHALL be read with one query that names window `n` (with `--tab-in-window <m>`, the same query SHALL also read the window's tab count, and the id SHALL be used only when `1 <= m <= tab count`); the query SHALL NOT probe for dialogs. With `--profile`, the id SHALL be the one a single profile-scoped enumeration reads for that window (for `--tab-in-window <m>`, the enumeration's tab `m` of that window), without a dialog probe; that enumeration SHALL be the profile check for the whole command, and later Apple events of the command SHALL NOT enumerate again to check the id against the profile (a window's profile does not change while it is open). Only a check made by the process that sends the Apple events SHALL count as that check. The private record of `<n>` that `exec` hands to each step with `--window-id <id>` words a miss; it SHALL NOT be taken as proof that the id belongs to the profile, whether it arrives in a command's arguments or in a request to the daemon. An id that arrives with that record under `--profile` SHALL be checked against the profile by its receiver before anything is read from or written to that window: once, when the command starts, by a command in the closed list below; once per request, by the daemon when it runs a script, and before the tab-ownership marker reads the title when the request carries one; and, by a command outside the list, exactly as a `--window-id <id>` the user typed is checked.

When the id cannot be read — no `n`-th window, a window with no tab, a tab `m` outside the window, an enumeration record without a window id, or, without `--profile`, a query that does not answer — the command SHALL keep the positional target, so that its first step fails, or runs, exactly as it did before this requirement, and SHALL write one note to stderr saying that `--window <n>` is looked up by its position at each step. `exec` is the one exception to the note: it SHALL NOT write the note for its own failed read, because the daemon, or the command of each step, makes an attempt of its own (see script-exec, "Shared target resolution"); the note is then written only by the one whose attempt fails too. What `exec` writes instead, when more than one step makes an attempt, is in script-exec as well. `js` and `wait`, which read the id themselves together with the current tab, SHALL write the same note when that gives none and they go on with the position, inside and outside a script (#377). Under `--profile`, an enumeration that times out or fails SHALL be reported as the command's error, not retried by the first step; for `exec` that command is `exec` itself, so no step runs and no per-step result is printed (see script-exec, "Shared target resolution"). `tab is-marked` and `tab unmark` SHALL report it with the exit status they give any other error, 2, and never with 1, which `tab is-marked` gives for a tab that carries no marker; the same holds for an id of another profile refused at command start. A cancelled command SHALL stop instead.

When the window whose id was read closes before a later step, or the tab `m` of it is gone, that step SHALL fail with a document-not-found error and SHALL NOT act on the window now in position `n`, on the front window, or on any other window. The error's pattern SHALL begin with `window <n> (window id <id> at command start)` (with `--tab-in-window`, `window <n> tab <m> (window id <id> at command start)`); it SHALL end with ` (profile: "<name>")` in two cases only, a closed list: (1) the check against `--profile` of an id at command start fails, because the id is not one of that profile's windows (this is what an `exec` step, or the daemon, reports for an id of another profile), and (2) a `js`, `wait` or `save-pdf` step under `--profile` cannot read the window's current tab. A pinned window that closes after the pin SHALL NOT get the suffix. The error's listing and hint SHALL be those of item 8 of "Document not found surfaces discoverable error". `js`, `wait` and `save-pdf` steps of an `exec` run that receive the resolved id SHALL name `<n>` the same way. So SHALL the error of these three that the tab of `--window <n> --tab-in-window <m>` is not there any more: they read its window's id when they start. Commands that resolve `--profile` once and pass no profile to their later calls (`get text`, `get html`, `save-image`, `upload` on its JavaScript path, `open`) list, for a window that is gone, the note of a window that is gone, not the profile's tabs.

The commands are a closed list: `back`, `check`, `uncheck`, `click`, `close`, `console`, `cookies get`, `cookies set`, `cookies clear`, `dblclick`, `drag`, `errors`, `fill`, `find`, `focus`, `forward`, every `get` subcommand, `highlight`, `hover`, every `is` subcommand, every `mouse` subcommand, `open` when it navigates (not `--new-tab` or `--new-window`), `pdf`, `press`, `reload`, `save-image`, `screenshot`, `scroll`, `scrollintoview`, `select`, `set media`, `snapshot`, every `storage` subcommand, `tab is-marked`, `tab unmark`, `type`, `upload`, and `exec` (only when some step, or the tab-ownership marker, uses the exec-level target). `close`, `pdf`, `screenshot`, and `upload` on its native paths then act as "Window-level commands act on the window they resolved" requires. The exceptions are also a closed list, each for its own reason: `js`, `wait` and `save-pdf` already resolve `--window <n>` once at command start and additionally require the current tab not to change; `tabs`, `tab focus`, `tab new` and `open --new-tab` read the window's id themselves before acting, and `exec` runs none of them (nor `tab <n>`, `open` or `close`) as a step, so none of them receives the id `exec` read (script-exec, Phase 1 command coverage; safari-browser#377); `tab <n>` with `--window <n>` and no `--profile` switches the tab in a single Apple event that names the window by its position (with `--profile` it uses the id the profile-scoped enumeration read); `pdf-cache get` reads one tab URL through a seam its tests inject, and nothing after it addresses the window; `open --new-window`, `documents` and `wait <ms>` read or act on no existing tab; and a command given no targeting flag keeps the front window, looked up at each Apple event (safari-browser#287), except `open --replace-tab`, which reads the id of the front window once (navigation, "Open URL in current tab"). A command added later that composes the shared targeting options SHALL resolve `--window <n>` this way or be added to this list of exceptions.

`click --mark-tab` (and `--mark-tab-persist`) SHALL resolve the id before it reads and rewrites the title, so the wrap, the click and the unwrap address the same window by id. Five rules of this requirement do not hold for it, a closed list, because its click goes to the tab that was marked (tab-ownership-marker, "The click goes to the marked tab"): (1) `<m>` is a position only until the tab is marked, and the click follows the tab when it moves in its window and shows the address that it had or one that the URL flag matches; (2) the current tab is settled before the mark, and the click goes to it also when another tab is the current one by then; (3) when the tab or its window is gone after the mark, the error is that the marked tab was not found again, not a document-not-found error, which it is when a tab that was named by its number is gone before the mark; (4) without `--window`, the id of the window is read before the mark too, for a command without a target as for `--profile` or `--window-id`; (5) when the id cannot be read, the command does not go on with the position: nothing is marked and nothing is clicked (tab-ownership-marker, "Ephemeral marker default"), and the note about the position is written as for any command. The tab-ownership marker of `exec` settles its tab in the same way.

`save-image` checks its target once before it reads the element. For `save-image --window <n>` without `--tab-in-window` and without `--profile`, that check SHALL be one query that names the window by the id read at command start and asks for its position, bounded at 2 seconds, and SHALL NOT enumerate the windows. A not-found answer to that query SHALL be the document-not-found error above, with the note of a window that is no longer open. Any other failure of it (a timeout, for instance) SHALL be the command's error, and the element SHALL NOT be read; before this requirement a failed id read at that point was ignored and the command went on.

The id read at command start is not carried to the next command: a second command started with `--window <n>` reads the `n`-th window again.

#### Scenario: A window raised mid-command does not redirect later steps

- **WHEN** user runs `safari-browser click --mark-tab --window 2 "#go"`
- **AND** window 2 has id 4711 when the command starts
- **AND** another window is raised to position 2 after the first Apple event
- **THEN** the title is read and wrapped, the element is clicked, and the title is unwrapped in `window id 4711`
- **AND** no AppleScript sent after the id was read addresses `window 2`

##### Example: upload without a flag while a window is raised

- **GIVEN** window 202 as the second window
- **WHEN** `upload <selector> <file> --window 2` runs without `--native` and `--allow-hid`
- **THEN** each JavaScript of it names window 202 by its id

#### Scenario: A window closed mid-command fails closed

- **WHEN** user runs `safari-browser get text --window 2 "#log"`
- **AND** window 2 has id 4711 when the command starts and closes before the text is read
- **THEN** the command fails with a document-not-found error whose pattern is `window 2 (window id 4711 at command start)`
- **AND** no text is read from the window now in position 2 or from the front window

#### Scenario: A tab of a window number

- **WHEN** user runs `safari-browser get url --window 1 --tab-in-window 3`
- **AND** window 1 has id 4711 and five tabs when the command starts
- **THEN** every reference after the id was read is `tab 3 of window id 4711`

#### Scenario: The id cannot be read at command start

- **WHEN** user runs `safari-browser get url --window 5` and Safari has two windows
- **THEN** the command writes one note that `--window 5` is looked up by its position, keeps it as a position, and fails with the document-not-found error that lists the open windows, as it did before this requirement

##### Example: the note of js and wait

- **GIVEN** `js --window 2 "1"` and `wait --window 2 --js "1"`
- **WHEN** the read of the id does not answer
- **THEN** each writes the note once
- **AND** when it answers, neither does

#### Scenario: A tab outside the window at command start

- **WHEN** user runs `safari-browser get url --window 1 --tab-in-window 9` and window 1 has three tabs
- **THEN** the command keeps the positional target and fails with the document-not-found error it reported before this requirement

#### Scenario: Window number within a profile

- **WHEN** user runs `safari-browser click --mark-tab --window 1 --profile Work "#go"`
- **AND** the first window of the profile `Work` is Safari's window 3, whose id is 4711
- **THEN** the id 4711 is read from one profile-scoped enumeration at command start
- **AND** the title reads and writes and the click address `window id 4711` without enumerating the windows again

#### Scenario: A resolved id of another profile is refused by its receiver

- **GIVEN** window id 4711 belongs to profile `Home`
- **WHEN** the daemon receives a script-run request whose target is `--window-id 4711` with the private record of window number 1 and `--profile Work`
- **THEN** no step SHALL read from window 4711 and its title SHALL NOT be rewritten
- **AND** each step that uses the request's target SHALL fail with a document-not-found error whose pattern is `window 1 (window id 4711 at command start) (profile: "Work")`; a request that carries the tab-ownership marker SHALL fail as a whole with that error
- **AND** the same arguments given to `get url` SHALL fail the same way before any tab is read

#### Scenario: A stuck Safari under a profile

- **WHEN** user runs `safari-browser get url --window 1 --profile Work` and the enumeration at command start times out
- **THEN** the command fails with that timeout after one enumeration

#### Scenario: The marker probes keep their exit status when the pin fails

- **WHEN** user runs `safari-browser tab is-marked --window 1 --profile Work` or `safari-browser tab unmark --window 1 --profile Work` and the enumeration at command start times out
- **THEN** the command exits with status 2 and reads no title
- **AND** `tab is-marked` SHALL NOT exit with status 1, which means the tab carries no marker

#### Scenario: save-image cannot read the position of the pinned window

- **WHEN** user runs `safari-browser save-image out.png --element img --window 2`, window 2 has id 4711 when the command starts, and the query for the position of window id 4711 times out
- **THEN** the command fails with that timeout and reads no element

#### Scenario: A window-level miss that nothing checked

- **WHEN** user runs `safari-browser get url --window 2`, window 2 has id 4711 when the command starts, and the read of the current tab of window id 4711 answers that the object was not found
- **THEN** the command fails with a document-not-found error whose pattern is `window 2 (window id 4711 at command start)`
- **AND** its one note says that the window, or its current tab, could not be found, and does not say that the window is no longer open
- **AND** no AppleScript is sent after the failed read

#### Scenario: open --replace-tab reads the id of the front window once

- **WHEN** user runs `safari-browser open <url> --replace-tab` with no targeting flag
- **THEN** the id of the front window is read once, and the page is loaded in the current tab of the window with that id

##### Example: the front window has id 101

- **GIVEN** the front window has id 101
- **WHEN** user runs `safari-browser open https://n.example/ --replace-tab`
- **THEN** the id of window 1 is read by one AppleScript, and the script that loads the page addresses `window id 101` and not `window 1`

#### Scenario: Other targeting flags are not resolved

- **WHEN** user runs a listed command with `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--document`, `--tab`, `--window-id`, `--profile` alone, or no targeting flag
- **THEN** no AppleScript is sent to resolve a window id before the command's own steps
- **AND** with `--mark-tab` or `--mark-tab-persist` one is, before the mark, unless `--tab-in-window` is given too
- **AND** `open --replace-tab` without a targeting flag reads one id, as the scenario before this one says

#### Scenario: A window-level command resolves the window number at command start

- **WHEN** user runs `safari-browser close --window 2`, `safari-browser pdf --allow-hid --window 2 out.pdf`, `safari-browser upload --native "input" f.txt --window 2` or `safari-browser screenshot --window 2 out.png`
- **AND** window 2 has id 5822 when the command starts
- **THEN** the id is read once, before any other Apple event of the command
- **AND** no AppleScript sent after it names `window 2`

##### Example: window-level commands and the window number

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | What happens after the first AppleScript | Result |
| --- | --- | --- |
| `close --window 2` | window 3 is raised to the front, so window id 5822 is now window 3 | the close script names `window id 5822` |
| `close --window 2` | window id 5822 closes | document-not-found with the pattern `window 2 (window id 5822 at command start)`; nothing is closed |
| `close --window 2 --tab-in-window 2` | nothing | the close script names `tab 2 of window id 5822` |
| `pdf --allow-hid --window 2 out.pdf` | nothing | the export script names `window id 5822` and never `window 2` |
| `upload --native "input" f.txt --window 2` | nothing | the read that checks the target and the script of the worker name `window id 5822` |
| `screenshot --window 2 out.png` | nothing | the bounds and the title are read from `window id 5822` |
| `close --window 2`, when the id of window 2 cannot be read | nothing | one note; the close script names `window 2` |
| `close --window 1 --profile Work` (windows 2 and 3 belong to `Work`) | nothing | the windows are enumerated once in the whole command; the close script names `window id 5822` |

---
### Requirement: Window-level commands act on the window they resolved

`close`, `pdf`, `screenshot`, `upload` on its native path (`--native` or `--allow-hid`), and `open` when it reveals an existing tab SHALL, once their target is resolved, name the target window as `window id <id>` in every AppleScript they send afterwards, where `<id>` is the id the resolution read for that window. After the resolution no AppleScript of the command SHALL name the target window by its position (`window <n>`), and none SHALL reach the target window through Safari's `front window`, except inside a check that stops the command unless `id of front window` is `<id>`. An enumeration that lists every window does not name the target, and neither does the new tab `open` creates in the front window when it leaves a window on another Space alone. The steps a System Events block performs on the file sheet of the front window are outside this sentence; that check is what guards them (see file-upload).

Two cases keep the position, and the list is closed:

1. `close`, `pdf` or `screenshot` was given no targeting flag and no `--profile`. The command acts on the front window with the scripts it sent before this requirement (safari-browser#287).
2. No id is available for the window: `--window <n>` stayed a position at command start (the note of "Window number resolved to its id at command start" was written), or the enumeration record of the resolved window carries no window id. The command sends the same scripts, with the same checks, with `window <n>` in place of `window id <id>`, except for these three, a closed list: the native `upload` path fails and opens no file dialog, because its worker holds one window by its id (file-upload); `screenshot` makes the two reads it made before this requirement (an existence probe, then the bounds and the name), and its page steps run in the window that Accessibility found at that position, by its number, which is Safari's id, with the checks of a step in a named tab when the target names a tab; when the enumeration record carries no window id they name the position the resolution found, without those checks; `pdf`'s export script by position has no existence check of its own, so a window that is gone ends it with Safari's own error and not with a document-not-found error.

Every targeting flag counts as a target for each of these commands: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window`, `--window-id`, `--tab`, `--document`, and `--profile` given alone. A command given any of them SHALL resolve it before it acts or captures anything, and SHALL fail as the resolution fails (no match, several matches, a profile with no open window) without acting on, or capturing, Safari's front window in its place. `screenshot` did not count `--profile` alone, `--url-exact`, `--url-endswith` and `--url-regex` before (safari-browser#233): it captured the front window whatever they named.

A window id the user typed with `--window-id` is never a position: the command names `window id <id>` whatever the enumeration record of that window carries.

When the resolution names one tab (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab`, `--document`, `--tab-in-window`, or the URL `open` was asked to reveal), the command SHALL name it `tab <t> of window id <id>`. `<t>` is a position inside that window (safari-browser#188).

When the tab was found by its URL (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, or the URL `open` was asked to reveal), the first AppleScript that acts on it (closes it, makes it the current tab, or raises its window) SHALL check the tab's URL before it acts, in that same AppleScript, and SHALL act only when the check holds. The check is case-sensitive. For `--url`, `--url-exact` and `--url-endswith` it holds when the URL still satisfies the flag and is the URL the resolution read for that tab, apart from what is behind `#` in either of the two. With `--first-match`, for `--url-regex`, and when the window is named by its position, it holds when the whole URL equals the one that was read. A URL longer than 2,000 characters is compared by its first 2,000. The flag alone is not enough: a tab that was still loading when the flag was matched can satisfy it by the time that it takes the position of the tab that was found. What is behind `#` may differ because a page writes there while it is used; with `--first-match` several tabs satisfied the flag, and that part can be all that tells them apart. A regular expression is not evaluated in AppleScript, and at a position there can be a tab of another window. For `open` it holds when the URL equals the requested URL. When the check fails the command SHALL fail with a target-changed error and SHALL NOT resolve the target again. The error SHALL say what the command had done by then, one of two, a closed list: (1) before any action of the command, that nothing was done to the tab; (2) in the native `upload` path after its tab script, at the read that checks the target or at the first checks of its worker, that the tab script had already run, so the tab was made current if it was not, and that the file input was not clicked and no window was raised. A tab named by its position (`--tab`, `--document`, `--tab-in-window`) is not checked. `pdf` and the native `upload` paths run the check on every tab the resolution names, whether or not it was the current tab of its window when it was resolved.

A step that runs in a named tab of `window id <id>` after the resolution (the read of the native `upload` path, and the page steps of `screenshot`) SHALL make three checks in the same AppleScript as the step, in this order, and SHALL NOT act when one fails: (1) the window still has a tab at position `<t>`; when it has fewer tabs the step fails with the document-not-found error below, also when the window still has other tabs; (2) that tab is still the window's current tab; (3) when the tab was found by its URL, the URL check of the paragraph above holds, the same check as in the first AppleScript that acts. A step that fails check (2) or (3) is not sent to any other tab, and the target is not resolved again. The native `upload` paths then fail with the target-changed error above; a page step of `screenshot` fails with an error that names the tab and says that the tab now at that position is not the window's current tab or does not pass the URL check, and that a tab closed or moved to its left also changes the position. Check (3) is what tells the tab from a neighbour that took its position when the tab closed: by position and current-tab alone the two are the same. Two tabs whose URLs are the same, or are the same in their first 2,000 characters, cannot be told apart, nor, where the check leaves out what is behind `#`, two that differ only there and both satisfy the flag. A tab whose own URL changed since the resolution, by a redirect or by the page, fails the check like a neighbour, except for what is behind `#` where the check leaves that out. The position is all the command has for a tab (safari-browser#188): when a tab to the left of the named tab closes, the named tab is one position lower and the step does not run, with a document-not-found error when the named position no longer exists and the error that names the tab otherwise. A tab named by its position has no check (3). The worker of the native `upload` path makes the same three checks in its first Safari block (file-upload).

The page steps of `screenshot --full` and `screenshot --element` (the size read, the scroll and its restore, the element-bounds read) SHALL run in the document the resolution fixed: `document of window id <id>` when the target names a window, and `tab <t> of window id <id>` when it names a tab. They SHALL NOT resolve the command's flags a second time.

When the target window is no longer open at a step that names it by its id, the command SHALL fail with a document-not-found error before that step acts: no tab is closed, no tab is made current, no window is raised, no keystroke or click is sent, and nothing is captured. The command SHALL NOT act on the window now in that position, on the front window, or on any other window. For a window whose id was read from `--window <n>` at command start, the error's pattern SHALL be the one "Window number resolved to its id at command start" defines. The same holds when the window is open but has no tab at the position the resolution named: the command SHALL fail with a document-not-found error before any tab is made current, any window is raised, or any keystroke is sent.

Two kinds of step are outside the paragraph above: what `pdf` does after its script (pdf-export), and the owner checks of `upload`'s worker after its first Safari block (file-upload). One that fails ends the command with an error of its own, which names what went wrong. That error is not a document-not-found error.

A script reports that its window is gone, that a named tab is gone, or that a check failed, by ending with an AppleScript error number of its own: 9002, 9003 and 9001. The command SHALL recognise these by the number at the end of the error, never by the error's text: the scripts include System Events blocks, whose error text can carry a window's name, which is a page's title.

The Examples below check the AppleScript text each command sends and the order it is sent in. What a keystroke, a raise or a capture does on a real Safari is outside their reach.

#### Scenario: A window raised after the resolution does not redirect the command

- **WHEN** user runs `safari-browser close --window 2`, window 2 has id 5822 when the command starts, and another window is raised to position 2 before the tab is closed
- **THEN** the current tab of `window id 5822` is closed
- **AND** no AppleScript sent after the id was read names `window 2`

#### Scenario: The target window closes before the command acts

- **WHEN** user runs `safari-browser close --window 2`, window 2 has id 5822 when the command starts, and that window closes before the tab is closed
- **THEN** the command fails with a document-not-found error whose pattern begins with `window 2 (window id 5822 at command start)`
- **AND** no tab of any other window is closed

#### Scenario: A tab found by its URL has moved

- **WHEN** user runs `safari-browser close --url work.example/a2`, the resolution finds it as tab 2 of window id 5822, and tab 2 of that window shows another URL when the close script runs
- **THEN** the command fails with a target-changed error
- **AND** no tab is closed

#### Scenario: No targeting flag

- **WHEN** user runs `safari-browser close` with no targeting flag and no `--profile`
- **THEN** the command sends the scripts it sent before this requirement, which name `window 1`

##### Example: references after the resolution

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Target at resolution | Window reference in every later AppleScript |
| --- | --- | --- |
| `close --window 2` | window 2 has id 5822 | `window id 5822` |
| `close --url work.example/a2` | tab 2 of window id 5822 | `tab 2 of window id 5822` |
| `close --window-id 5822 --tab-in-window 2` | window id 5822 | `tab 2 of window id 5822` |
| `pdf --allow-hid --window 2 out.pdf` | window 2 has id 5822 | `window id 5822` |
| `upload --native "input" f.txt --window 2` | window 2 has id 5822 | `window id 5822` |
| `screenshot --window 2 out.png` | window 2 has id 5822 | `window id 5822` |
| `open https://work.example/b1` | tab 1 of window id 6933 shows that URL | `window id 6933` |

##### Example: the URL check before acting

| Flag | URL the resolution read | URL of the tab when the script runs | Result |
| --- | --- | --- | --- |
| `--url work.example/a2` | `https://work.example/a2` | `https://work.example/a2#top` | acts |
| `--url work.example/a2` | `https://work.example/a2` | `https://work.example/a2?x=1` | target-changed error |
| `--url work.example` | `https://work.example/a2` | `https://work.example/other` | target-changed error |
| `--url work.example/a2` | `https://work.example/a2` | `https://work.example/A2` | target-changed error |
| `--url-exact https://work.example/a2` | `https://work.example/a2` | `https://work.example/a2#top` | target-changed error |
| `--url-endswith /a2` | `https://work.example/a2` | `https://other.example/a2` | target-changed error |
| `--url work.example --first-match` | `https://work.example/a2` | `https://work.example/a2` | acts |
| `--url work.example --first-match` | `https://work.example/a2` | `https://work.example/a3` | target-changed error |
| `--url work.example --first-match` | `https://work.example/a2` | `https://work.example/a2#top` | target-changed error |
| `--url-regex 'a[0-9]$'` | `https://work.example/a2` | `https://work.example/a2` | acts |
| `--url-regex 'a[0-9]$'` | `https://work.example/a2` | `https://work.example/a3` | target-changed error |
| `--url-regex` on a URL of 2,500 characters | that URL | a URL with the same first 2,000 characters | acts |
| `--tab-in-window 2` | (not read) | any URL | acts |

#### Scenario: The file dialog for a profile, when its window has closed

- **WHEN** a native upload with `--profile Work` finds its window gone before the page is read
- **THEN** the document-not-found error SHALL list the pages of the profile `Work` that are left, and none of another profile

#### Scenario: A page that is open is gone before it is shown

- **WHEN** `open` with `--profile` finds the page open, and the tab or its window closes before the tab is made current or the window is raised
- **THEN** the document-not-found error SHALL list the pages of that profile only

##### Example: within a profile

- **GIVEN** the profile `Work` with `https://work.example/a1`, `https://work.example/a2` and `https://work.example/b1`, and a window of another profile with pages of `home.example`
- **WHEN** `open --profile Work https://work.example/a2` finds tab 2, and that tab closes
- **THEN** the error lists pages of `work.example` and none of `home.example`

#### Scenario: A window without an id is not counted within the profile twice

- **WHEN** Safari gives no id for the windows, and a command, or a step of a script in the daemon, has `--profile`
- **THEN** every AppleScript after the resolution SHALL name the window that the resolution found, and SHALL NOT count its number within the profile again

##### Example: every command and step

Safari's windows, front to back, belong to the profiles 工作, P and P.

| Flags, with `--profile P` | Window |
| --- | --- |
| `--window 1` | 2 |
| `--window 2` | 3 |
| `--document 2` | 2 |
| `--url w2.example --first-match` | 2 |

##### Example: cases that keep the position

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | State at command start | Window reference |
| --- | --- | --- |
| `close` | as above | `window 1`, scripts unchanged |
| `close --window 2` | the id of window 2 cannot be read | `window 2`, after the one note |
| `screenshot --full --window 2 out.png` | the id of window 2 cannot be read at the start, and Accessibility finds the window with number 5822 there | `window 2` for the bounds and the name, `window id 5822` for the page steps |
| `close --window 5` | as above | the one note, then the document-not-found error it gave before |
| `close --profile Work` | windows 2 and 3 belong to the profile `Work` | `window id 5822` |
| `close --window-id 5822` | the enumeration record of that window carries no id | `window id 5822`: a typed id is never a position |
| a tab found by `--url` | the enumeration record of its window carries no id | `window <n>` |
| `screenshot --profile Work out.png` | windows 2 and 3 belong to the profile `Work` | `window id 5822`: `--profile` alone is a target |
| `pdf --allow-hid --window 2 out.pdf` | the id of window 2 cannot be read, and window 2 closes before the export script runs | `window 2`; the script ends with Safari's own error, not a document-not-found error |

##### Example: checks of a step in a named tab

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window. Each row is one page step of `screenshot --full` after the window was found; the read of a native `upload` makes the same checks.

| Command | What changed since the resolution | The step |
| --- | --- | --- |
| `screenshot --full --url work.example/a1 out.png` | nothing | runs in tab 1 of `window id 5822` |
| `screenshot --full --url work.example/a1 out.png` | tab 1 of window id 5822 was closed; `https://work.example/a2` is now tab 1 and current | does not run: the error names `tab 1 of window id 5822` and says the tab now at that position is not current or does not show the URL the target was found at |
| `screenshot --full --url work.example --first-match out.png` (three tabs match; the first is tab 1 of window id 5822) | that tab was closed; `https://work.example/a2`, which satisfies the same flag, is now tab 1 and current | does not run: the same error (its URL is not the URL the resolution read) |
| `screenshot --full --url work.example/a2 out.png`, when tab 2 is the current tab of window id 5822 | tab 1 of that window was closed, so the named tab is now tab 1 and the window has one tab | does not run: document-not-found, pattern begins `window id 5822 tab 2` |
| `screenshot --full --url home.example/2 out.png`, when tab 2 is the current tab of window id 4711 | tab 1 of that window was closed, so the named tab is now tab 1 and `https://home.example/3` is tab 2 | does not run: the error names `tab 2 of window id 4711` and says that a tab closed or moved to its left also changes the position |
| `screenshot --full --url work.example/a1 out.png` | tab 2 of window id 5822 became current | does not run: the same error |
| `screenshot --full --url work.example/a1 out.png` | tab 1 now shows `https://other.example/` | does not run: the same error |
| `screenshot --full --url-regex 'a1$' out.png` | tab 1 now shows `https://work.example/x/a1`, which the pattern still matches | does not run: the same error (the URL the resolution read is compared) |
| `screenshot --full --window-id 4711 --tab-in-window 1 out.png` | tab 1 of window id 4711 was closed; two tabs are left | runs in the tab now at position 1: a tab named by its position has no URL check |
| `screenshot --full --window-id 6933 --tab-in-window 1 out.png` | window id 6933 has no tab left | does not run: document-not-found, pattern `window id 6933 tab 1` |
| `upload --native "input" f.txt --window-id 5822 --tab-in-window 2`, at the read | tab 2 of window id 5822 was closed; one tab is left | does not run: document-not-found, pattern `window id 5822 tab 2`; not the target-changed error |

The order of the three checks is part of the Example: with one tab left, position 2 is neither there nor current, and the answer is document-not-found.

##### Example: every targeting flag is a target

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window. Windows 2 and 3 belong to the profile `Work`; no window belongs to `Wrok`.

| Command | Result |
| --- | --- |
| `screenshot --profile Work out.png` | resolves the first window of `Work`; the bounds and the name are read from `window id 5822` |
| `screenshot --profile Wrok out.png` | document-not-found before anything is read for a capture; the front window is not captured |
| `screenshot --url-exact https://work.example/a1 out.png` | the bounds and the name are read from `window id 5822` |
| `screenshot --url-exact https://nowhere.example/ out.png` | document-not-found; the front window is not captured |
| `screenshot --url-endswith /1 out.png` | the bounds and the name are read from `window id 4711` |
| `screenshot --url-regex 'work\.example' out.png` (three tabs match) | the ambiguous-match error; the front window is not captured |
| `screenshot --url-exact https://work.example/a2 out.png` | refused: the target is a background tab |
| `screenshot out.png` | no target: the front window, as before this requirement |

##### Example: what a target-changed error says

| Where the check failed | The error says |
| --- | --- |
| before any action of the command (`close`, `pdf`, `open`, the tab script of `upload`) | nothing was done to the tab: no tab was closed or switched, no window was raised, no keystroke was sent |
| `upload`, at the read that follows its tab script or at the first checks of its worker | the tab script had already run, so the tab was made current if it was not; the file input was not clicked and no window was raised |

Each of the two names the target (`window id 5822 tab 2`) and none says that the target was resolved again.

##### Example: markers by number

| Error a script ended with | Result |
| --- | --- |
| any text, ending `(9001)` | target-changed error |
| any text, ending `(9002)` | document-not-found error |
| any text, ending `(9003)` | document-not-found error |
| a System Events error that names a window titled `SB_WINDOW_GONE`, `SB_TARGET_CHANGED` or `SB_TAB_GONE`, ending `(-1728)` | passed through unchanged |
| a Safari error ending `(-1728)`, in a step the command marks as a Safari read | document-not-found error |
| the same error, in any other step | passed through unchanged |

---
### Requirement: A large JavaScript result under a profile resolves a positional target once

A JavaScript result too large for one answer is stored in the page and read back by one call of the bridge (`doJavaScriptLarge`, which `snapshot` falls back to) over several round trips: the store first, then the reads of the chunks. Depending on the answers and on whose slot it is, the call also reads the length, reads the progress of the stored code, and removes the slot with a script of its own. When the bridge is called with a profile and a target that is still a position (the front window, window N, or tab M of window N), it SHALL resolve the target within the profile once, before the store, and SHALL give every round trip of the call that resolution: the window's id when the enumeration record carries one, and Safari's own window number when it carries none. The resolution has applied the profile, so the store SHALL NOT be given the profile again: given it, a number that is already Safari's own would be counted within the profile a second time. A target that already names a window by its id is not resolved here, and the store is given the profile with it; `--window-id`, a resolved tab, and a `--window N` whose id was read at command start (#354) arrive that way. Without a profile a positional target is passed on as it is, and no enumeration is read to resolve it.

With a window id, every round trip addresses the window the result was stored in, and a miss that a round trip after the resolution reports names `window id W`, not the `--window N` that was typed (a failure to remove the slot is not reported). Without one (the record carried no id) the resolution is a position, not a window: each round trip looks that position up again, so a window raised during the call can move the later round trips to another window, and a miss that a round trip reports names Safari's own window number and lists every profile's tabs (the exception named in the requirement "Document not found surfaces discoverable error").

A window-level target (the front window, or window N) is resolved to a window, not to a tab: each round trip reads the tab that is current in that window at that moment, as it does without a profile.

`snapshot` makes its first read with one call of its own and calls this read, with the same target, only when that answer is empty or is not a JSON object or array. With a profile, when that target is still a position, the two calls resolve it separately, each within the profile: the second can fail in a resolution of its own after the first call succeeded, and that failure is the resolver's `documentNotFound`, not a miss of a read.

#### Scenario: a window number under a profile

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and Safari's front window belongs to another profile
- **AND** the bridge's large read is called with window 2 as a position and the profile `Work` (a `--window 2 --profile Work` whose window id could not be read at command start)
- **THEN** the store, every chunk read, and the length read and the cleanup when they are sent, address window id 404
- **AND** the windows are listed once for the call

#### Scenario: a profile with no other target flag

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and Safari's front window belongs to another profile
- **AND** the bridge's large read is called with the front window and the profile `Work` (`--profile Work` and no other target flag)
- **THEN** every round trip addresses window id 303, and none addresses Safari's front window

#### Scenario: an enumeration record without a window id

- **WHEN** the enumeration carries no window ids and the first window of the profile `Work` is Safari's window 2
- **AND** the bridge's large read is called with window 1 as a position and the profile `Work`, and no window is raised during the call
- **THEN** every round trip addresses Safari's window 2
- **AND** the store does not take that 2 for the second window of `Work`

#### Scenario: without a profile

- **WHEN** the bridge's large read is called with window 2 as a position and no profile, and the read succeeds
- **THEN** every round trip addresses Safari's window 2, and no enumeration is read


<!-- @trace
source: fix-pr-717-review
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/SaveImageCookieSlotTests.swift
  - CLAUDE.md
  - Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
  - Tests/SafariBrowserTests/TransferBudgetTests.swift
  - Tests/SafariBrowserTests/ResultSlotGoneTests.swift
-->

---
### Requirement: A tab resolved from a URL pattern is checked again when its content is read

When a command resolved a URL flag (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) to a tab whose window id is known, each later read of that tab through the bridge's JavaScript entry point or its read of the page's text or source (`get text` without a selector, `get source`) SHALL check first that the tab's URL still satisfies the pattern. For the first three flags the check is in the same AppleScript as the read; for `--url-regex` it is a script of its own just before it. The check and the read are separate Apple events, so a navigation that lands between them is not detected. A script that writes to the page through the same entry point (`tab unmark`, for one) is checked and made again in the same way, warnings included. What `tab unmark` writes comes from the title it read, so it SHALL write only in a tab that still has that title, whether its characters are composed or not. There are four exceptions: the page steps of `screenshot` (`--full`, `--element`) check the position of the tab, not its URL, as the screenshot specification says; the click of `upload --native` goes to the current tab of the window by its number (#353); the removal of the buffer of a failed `upload --js` goes to the place in which the last script of the upload ran, whatever address is there by then, as the file-upload specification says (the name of the buffer is its own, so nothing else is removed); and the title that an ephemeral marker replaced is put back in the page that was marked, which is told by what the marker left in it and not by its address, as the tab-ownership-marker specification says ("The marker stays with one tab").

When the check fails, or the tab or its window is gone, the pattern SHALL be looked up once more, within the profile the tab was resolved in, and the read SHALL be made again only in a tab of the same window. Otherwise the command SHALL fail and SHALL NOT print the other page's content.

With `--first-match`, a command that hands the flag to those reads SHALL apply it to that second lookup as well: when several tabs match by then, the first of them is taken, and when it is in the same window the read is made there. Once that read was answered and an empty text was not found to be a dialog's doing, a second warning on standard error names the tab; when the second lookup ends on a tab that changed again, the command fails and that warning SHALL NOT be printed. When a single tab matches by then, it is used without a warning. Two commands print no second warning: `save-pdf`, whose output has the address that was read, and `wait --js`. What a `wait` does when its tab leaves the URL is the matter of the `wait` specification, which says that the wait fails; `wait --js` does not do that yet when another tab matches (#475).

When a later read of a long element comes to a tab that has no such element, `get text` and `get html` SHALL fail with the error for an element that was not found. The later reads of one command (a text or HTML too long for one answer, the steps of `find`, the second read of `snapshot`, `js --large`) SHALL go to the tab the read before them was answered by, so that tab is looked up once and named once. What a read in parts stored is in the page of one tab: when that tab changes in the middle, the command fails. `find` with `fill` SHALL take one step, which looks for the element and fills it, so no other tab can come in between. `find` with `click` SHALL take two: the first looks for the element, scrolls to it and looks at what covers it, and the second clicks it. The element that `find` found is in the page of one tab as well: when the second step comes to another tab, or the page no longer has the element, the command SHALL fail and SHALL NOT click or fill anything, not an element that an earlier `find` left there either. When `js` sent its code to another tab than the one whose address it had read, that address SHALL NOT be used to tell a navigation. When the code itself took its tab away from the pattern, `js` SHALL report that navigation, whether no other tab, one or several match by then, and SHALL NOT name another tab: nothing ran there. It SHALL report a navigation only for code that is known to run: code that parses here in one of the two forms, or whose reply said that its result is ready to be read, or whose result had a length when it was asked for, which an empty result has too. For other code (it parses in neither form here, or is too long to be checked) the page can have left by itself at any moment, so `js` SHALL fail then, SHALL NOT say that the code navigated the page or ran, and SHALL NOT send it in its second form once it has seen, when it read the address after the first form, that the page changed. The check and the second form are separate steps: a page that leaves between them is not seen by that check, and the second form then goes to the page that came. With a URL flag the second form is a read like the others of this requirement: when the tab no longer matches, it is looked up once more in the same window, and the form goes to another tab there that matches. `js --large` reads its result in steps, so its tab can also be closed or moved in between. It SHALL compare the addresses of all tabs of the window from before the code was sent with those afterwards, and SHALL report a navigation only when the tab at its place shows another address, the tabs to its left show what they showed, and those to its right are all still there in their order; tabs that were opened meanwhile do not matter. It SHALL NOT report one when the address the tab had is on the right once more than before, because a new tab in front of it pushed it aside, or when its place shows the address the next tab had, because it was closed. A navigation to the address of the next tab, and one whose code opened a second tab at the old address on its right, look the same and are not reported either. Otherwise it SHALL fail, also when the code did navigate its tab and another tab was closed, moved or navigated meanwhile. This holds for every target, with and without a URL flag, but a command whose target is the current tab of a window fails before that when another tab has become the current one, as it does elsewhere. Safari has no id for a tab, so one case looks the same and is taken for a navigation: the tab is closed and a new one is opened in its place, as when the tab was the last one. When a new tab comes in front of a tab that navigates as well, the address that is reported is the one of the new tab. A navigation of that tab that somebody else made meanwhile is taken for one of the code. Without `--large`, and with it when Safari gave no id for the window of the target, only the address at the position of the tab is compared, so a tab that is closed right after the code ran can be taken for one that navigated. A step of `exec` that a daemon runs itself prints none of these warnings, as it does not print the first one; a step that `exec` runs as a command of its own prints what that command prints. `get text`, `get html`, `get value` and the element read of `save-image` hand the flag on. `save-image --with-cookies` SHALL NOT: with several other matches it fails as ambiguous. A single other match in the same window is still used there, and the cookie download then looks its target up for itself, so the two steps are not guaranteed to run in one tab.

#### Scenario: A resolved tab that navigates before get text reads it

- **WHEN** a URL flag matches one tab, and that tab navigates to a URL the pattern does not match after the resolution and before the read
- **THEN** `get text` fails with the target-changed error
- **AND** prints no text

##### Example: each URL flag

| Flag | Tab at resolution | Tab at the read | Result |
| ---- | ----------------- | --------------- | ------ |
| `--url w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-exact https://w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-endswith w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-regex w1\.example/2$` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |

#### Scenario: The tab leaves the pattern before its source is read

- **WHEN** a URL flag was resolved to a tab, and that tab navigates away from the pattern before `get source` reads it
- **THEN** the source of that other page is not printed

##### Example: the source of the named page

- **GIVEN** `get source --url a.example --first-match` with tabs 1 and 2 of one window, and tab 1 navigates elsewhere right after the first lookup

| Tab 2 shows | Result |
| ----------- | ------ |
| `https://a.example/2` | the source of tab 2 |
| `https://b.example/2` | target changed, and nothing is printed |

#### Scenario: The first match navigates away before the read

- **WHEN** `--url w1.example --first-match` was resolved to tab 1 of a window whose tabs 1, 2 and 3 match, and tab 1 navigates elsewhere before the read
- **THEN** the read is made in tab 2 of that window
- **AND** standard error names tab 2 in a second `--first-match` warning

##### Example: each command

| Command | First read goes to |
| ------- | ------------------ |
| `get text` | tab 2 |
| `get text "#sel"` | tab 2 |
| `get html "#sel"` | tab 2 |
| `save-image out --element svg` | tab 2 |

##### Example: get value

- **GIVEN** the same window, and tab 1 navigates elsewhere right after the first lookup
- **WHEN** `get value "#f" --url w1.example --first-match` runs
- **THEN** the value is read in tab 2, and standard error names tab 1 and then tab 2

##### Example: a long text

- **GIVEN** the same window, tab 2 holds a text too long for one answer, and tab 1 navigates elsewhere before the first read, or only before the text is read in parts
- **WHEN** `get text --url w1.example --first-match` runs
- **THEN** the whole text of tab 2 is printed, the tabs were listed twice, and standard error names tab 1 and then tab 2, each once

##### Example: tab unmark

- **GIVEN** tab 1 has a marked title and tab 2 has the title `second`, marked or not, and tab 1 navigates elsewhere after the first lookup
- **WHEN** `tab unmark --url w1.example --first-match` runs
- **THEN** the title of tab 2 is `second` without a marker, and no tab gets a title of another

##### Example: tab unmark, composed characters

- **GIVEN** a marked title with `が` and `é` as single characters, and a script that arrives in Safari with them decomposed
- **WHEN** `tab unmark` runs
- **THEN** the marker is gone and the title reads as before

##### Example: js --large, before the code is sent

- **GIVEN** tabs 1 and 2 match, and tab 1 leaves the pattern after `js --large '__reload()'` made the place for its result there
- **WHEN** the code runs in tab 2 and replaces the page at the same address
- **THEN** the command fails because the page was replaced, no navigation is reported, and tab 2 is named once

#### Scenario: The cookie download does not follow the first match

- **WHEN** `save-image --with-cookies` was resolved with `--first-match`, the tab navigates elsewhere before the read, and several other tabs match
- **THEN** the command fails as ambiguous and reads no tab

##### Example: several other matches

- **GIVEN** tabs 1, 2 and 3 of one window match `w1.example`, and tab 1 navigates elsewhere right after the first lookup
- **WHEN** `save-image out --element img --with-cookies --url w1.example --first-match` runs
- **THEN** it fails with the ambiguous-match error, and standard error names tab 1 only

#### Scenario: The code of js navigates its own tab

- **WHEN** `js` runs code in the tab `--url` found, and the code takes that tab to an address the pattern does not match
- **THEN** the command reports the navigation and the new address, and the exit code is 0

##### Example: with and without another match

- **GIVEN** `--url w1.example --first-match` found tab 1, and tab 2 matches as well, or no other tab does
- **WHEN** the code, with and without `--large`, takes tab 1 to `https://elsewhere.example/home`
- **THEN** the note names that address, and no warning names tab 2

##### Example: two more tabs that match

- **GIVEN** `js --large --url w1.example` found tab 1, the only one that matched
- **WHEN** two tabs that match are opened, and the code takes tab 1 to `https://elsewhere.example/home`
- **THEN** the note names that address, and the exit code is 0

##### Example: two more tabs that match, without --large

- **GIVEN** the same, and code that gives 300,000 characters
- **WHEN** `js` runs without `--large`, and the tabs change before the result is read back
- **THEN** the note names that address, and the exit code is 0

##### Example: a window without an id

- **GIVEN** `js --large` whose target is the front window by its position, because its id could not be read
- **WHEN** the address at that position is another one after the code ran
- **THEN** that counts as a navigation, as it does without `--large`

#### Scenario: Code that is not known to run

- **WHEN** `js` was given code that parses in neither form here, or that is too long to be checked, and the page goes to another address while the command runs
- **THEN** the command fails, and does not say that the code navigated the page

##### Example: at any moment, for any target

- **GIVEN** `js 'var ('`, with and without `--large`, and with no target, `--window 1`, `--url w1.example` or `--url w1.example/1`
- **WHEN** the page goes from `https://w1.example/1` to `https://w1.example/new` by itself after any one of the scripts that the command sends
- **THEN** the exit code is not 0, and standard error does not say that the code navigated the page

##### Example: after the second form

- **GIVEN** `js '1 +'`, for which neither form gives a reply
- **WHEN** the tab is found at another address after the second form
- **THEN** the command fails and says that it is not known whether the code ran, and the code was sent twice, once in each form

##### Example: code that is too long to be checked

| `js` with more than 1,000,000 characters; the result is 300,000 characters, or with `--large` also empty or one newline | The page leaves | Result |
| --- | --- | --- |
| `--large` | right after the code was sent, to an address `--url` does not match | fails, no navigation is reported |
| `--large` | after the length of the result was read, to an address that `--url` matches, or not | the navigation is reported, exit code 0 |
| without `--large` | after the reply said that the result is ready to be read, to either | the navigation is reported, exit code 0 |

#### Scenario: The tab of js --large goes away while its result is read

- **WHEN** the tab in which `js --large` ran its code is closed or moved before the result was read
- **THEN** the command does not say that the code navigated the page, and fails unless the tab is found again where it moved to

##### Example: closed and moved

- **GIVEN** `js --large --url w1.example --first-match` stored a result of 300,000 characters in tab 1, and tab 2 matches as well, or not
- **WHEN** tab 1 is closed, or moved behind the others, before the first part is read
- **THEN** standard error names no address the code went to, and the exit code is 0 only for the moved tab when no other one matches

##### Example: what the tabs show

- **GIVEN** a window with the tabs 1, 2 and 3, and code that ran in tab 2

| Meanwhile | A navigation is reported |
| --- | --- |
| tab 2 went to another address, with or without a new tab next to it or at the end | yes |
| tab 2 went to another address, and tab 1 or tab 3 did so too, or tab 3 was closed | no |
| tab 2 was closed, with or without a new tab at the end | no |
| tab 2 was closed, a new tab came at the end, and the tab now at 2 went to another address | no |
| tab 2 was moved to the end | no |
| a new tab came in front of tab 2 | no |
| tab 2 was closed, and a new tab with the address of tab 3 came at the end | no |
| tab 2 went to the address of tab 3 | no |
| (the code ran in tab 3) tab 3 was closed and a new tab came in its place | yes |

#### Scenario: The tab goes away between two steps of find

- **WHEN** `find` with `click` and `--first-match` found an element in tab 1, tab 1 leaves the pattern before the click, and tab 2 matches
- **THEN** the command fails and nothing is clicked in either tab

##### Example: click and fill

- **GIVEN** an earlier `find` left another element in tab 2
- **WHEN** `find role x click` comes to tab 2 for its second step
- **THEN** that element gets no click, and the exit code is not 0
- **AND** `find role x fill hello` has no second step: the element gets its value in the tab in which it was found

##### Example: how often the page is asked

| `find role x` with | scripts that run in the page | events of the element |
| ------------------ | ---------------------------- | --------------------- |
| `click` | 2 | one `click` |
| `fill text` | 1 | `input`, then `change` |

#### Scenario: The second choice navigates away too

- **WHEN** the tab the second lookup picked navigates elsewhere before it is read
- **THEN** the command fails with the target-changed error
- **AND** standard error holds only the first `--first-match` warning

##### Example: get text and get value

- **GIVEN** tabs 1, 2 and 3 of one window match `w1.example`, tab 1 navigates elsewhere after the first lookup and tab 2 after the second
- **WHEN** `get text --url w1.example --first-match` or `get value "#f" --url w1.example --first-match` runs
- **THEN** it fails with the target-changed error, two lookups were made, and one warning was printed

#### Scenario: A tab that navigates during upload --js

- **WHEN** the tab of `upload --js --url w1.example/2` navigates to a URL the pattern does not match while the file is being transferred, and no other tab matches
- **THEN** the command fails and puts nothing into the file input

##### Example: the tab leaves the pattern

- **GIVEN** the tab navigates right after the page side of the transfer was prepared
- **WHEN** the next step looks the pattern up
- **THEN** the command fails with the document-not-found error, and no script that sets the input's files is sent

<!-- @trace
source: fix-pr-714-review
updated: 2027-01-02
code:
  - docs/roundtrip-benchmark.md
  - Tests/SafariBrowserTests/ResultSlotGetTests.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Tests/SafariBrowserTests/PageRoundTripTests.swift
-->

---
### Requirement: No tab in front

When a command without a targeting flag and without `--profile` asks Safari for the page in front and Safari answers that it could not find it (the error numbers -1719 and -1728, and -10006 for `open --replace-tab`, which sets the page), the system SHALL ask how many windows there are and how many tabs the front window has. `pdf` and the file dialog of `upload` SHALL ask this before they announce or do anything. The file dialog of `upload` without a targeting flag and without `--profile` is for the window that is in front when the command starts, at the look before it as well as for the click. Once a command knows that nothing is there, it SHALL NOT ask again. `click --mark-tab` looks for the tab in front before it marks the title; when none is there, that look is the one that asks, and nothing is marked. The look for a tab that an earlier command opened in the background comes before the command and can ask for itself. `exec --mark-tab` in the daemon is several commands in this sense: each step, and the title that is put back at the end, can ask once. When there is no window, the error SHALL say so and name `safari-browser open <url>`. When the front window has no tab, the error SHALL say so and name the ways on: opening a page, or naming a tab. When a tab is there, or Safari does not answer that question within 2 seconds, the error SHALL be the one Safari gave. The time is not limited for a step that runs inside the daemon's `exec` request, where no script has a limit of its own. The command SHALL NOT run in another window, and SHALL NOT read or list the tabs of another window. Commands that treat this state in their own way are not part of this requirement, only these: `open` makes a new document when there is no window, `tabs` lists none, `close` says that there is nothing to close, and `tab <N>` says that there is no such tab. With `--profile` the window is one of that profile, about which the front window says nothing: the error SHALL NOT be this one, but the one that the command gave before, the one of Safari or that the target was not found.

#### Scenario: No tab in front

- **WHEN** a command that reads or acts on the page in front runs without a targeting flag and without `--profile`, and the front window has no tab or Safari has no window
- **THEN** the command fails and the error says which of the two it is and what to do
- **AND** nothing runs in another window

##### Example: what the error says

- **GIVEN** `js`, `get url`, `click a`, `reload` or `snapshot` without a targeting flag and without `--profile`, and Safari answers -1728

| Safari then says | The error |
| ---------------- | --------- |
| there is no window | names `safari-browser open <url>` |
| the front window has no tab | names `safari-browser open <url>`, `safari-browser documents --json`, `--url` and `--window-id` with `--tab-in-window` |
| the front window has 2 tabs | the one with -1728 |
| nothing in time | the one with -1728 |

##### Example: the two that drive a dialog

- **GIVEN** Safari without a window, or a front window without a tab
- **WHEN** user runs `pdf --allow-hid out.pdf` or `upload --native "input" file` without a targeting flag and without `--profile`
- **THEN** the error says which of the two it is, and nothing else was asked of Safari

##### Example: the file dialog without an answer

- **GIVEN** `upload --native "input" file` without a targeting flag and without `--profile`, no answer to how many tabs there are, and -1728 for the page in front
- **WHEN** the command fails
- **THEN** the error is the one with -1728, and the tabs of other windows were not listed

##### Example: a target that is named

- **GIVEN** a front window without a tab, and no tab whose address holds `nowhere`
- **WHEN** user runs `pdf --allow-hid out.pdf` or `upload --native "input" file` with `--url nowhere`, with or without `--profile Work`, or with `--profile Play`, which no window is of
- **THEN** the front window is not asked about, and the error says that the target was not found

##### Example: which page the file dialog is for

- **GIVEN** a front window with a page, and no window 99
- **WHEN** user runs `upload --native "input" file --window 99`
- **THEN** the error says that the target was not found, before anything is said about the clipboard or clicked
- **AND** without a targeting flag and without `--profile` both the look before the dialog and the click are for the page in front, and otherwise they are for the window that was found
- **AND** when that window goes away before the click, the error names that window, with `--window 1` too, and no page of another window is listed

##### Example: a window that has an id

- **GIVEN** a front window whose id is 71 and which has no tab
- **WHEN** user runs `get url`
- **THEN** its page is asked for by that id, the question about its tabs has a limit of 2 seconds, and the error says that the front window has no tab

##### Example: a click with a marker

- **GIVEN** `click a --mark-tab`, and a front window without a tab, or no window
- **WHEN** the tab to mark is looked for
- **THEN** the error says which of the two it is, it was asked once what is in front, and nothing was marked

#### Scenario: The file dialog for a profile

- **WHEN** user runs `upload --native` with `--profile` and no other targeting flag
- **THEN** the page is that of the first window of the profile, whatever is in front

##### Example: a page of another profile in front

- **GIVEN** a page of another profile in front, and windows 2 and 3 as the windows of the profile `Work`
- **WHEN** user runs `upload --native "input" file --profile Work`
- **THEN** the file field is clicked in window 2 and nowhere else, and window 2 is raised for the file dialog

---
### Requirement: The error of a program that ran out of time names no script

When a program that the CLI starts through its process runner (`SafariBridge.runProcessWithTimeout`, which every `osascript`, `screencapture` and `killall` of a command that has a time limit goes through) runs into its time limit, the error of the runner SHALL name the program and the number of seconds, and SHALL NOT contain what the program was given (#518): a script holds the address of a page, with its query, and hides what comes after it. A command that puts an error of its own in the place of this one, as `save-image` does, words it as its own requirement says, and SHALL NOT add what the program was given either. The worker of `mcp` and the version check of `self-update` start their programs in other ways, and are not meant here. This SHALL hold for the payload of the error as well, because an error is printed by its payload in some places, as in the log of a daemon. The hint about Console.app SHALL follow as before.

#### Scenario: a program that runs out of time

- **WHEN** `osascript` runs into its time limit with a script that sets the address of a tab
- **THEN** the error gives the number of seconds and names `osascript`
- **AND** neither the error nor its payload contains a line of the script or the address

##### Example: a script with an address in it

- **GIVEN** a script that takes 60 seconds and has `https://a.example/reset?token=SECRET` in it, and a limit of half a second
- **WHEN** it is run
- **THEN** the error begins with `Process timed out after 1 seconds: /usr/bin/osascript`, and the next line is the hint
- **AND** it contains neither `SECRET`, `a.example` nor `delay`

---
### Requirement: A tab that changed under a profile

When a command that is bound to the current tab of a window (`js`, `wait`) was given `--profile` and no other targeting flag, and that tab closed or another one became the current one, the error SHALL name the front window of that profile, and not the front window: a window of another profile can be in front of it (#534). The error SHALL NOT say that the page was loaded anew: that is said of a tab that was marked only, since these commands do not notice it.

#### Scenario: A tab that changed under a profile

- **WHEN** `js` or `wait` runs with `--profile` alone, and another tab becomes the current one before the script runs
- **THEN** the command fails, and the error names the front window of the profile

##### Example: another window in front

- **GIVEN** a window of the profile `Home` in front of window 7 of the profile `Work`, whose first tab is the current one
- **WHEN** `js "1" --profile Work`, `wait --js "true" --profile Work` or `wait --for-url a.example --profile Work` runs, and the second tab becomes the current one
- **THEN** the error names "the current tab of the front window of profile "Work" (window id 7 tab 1 at command start)"
- **AND** without `--profile`, and with window 7 in front, it names "the front window's current tab (window id 7 tab 1 at command start)"

---
### Requirement: Several windows need a target

When Safari has two or more windows with tabs, a command that works on the page or the window in front and names no target SHALL do nothing and fail (#287). Which window is in front changes with every click of the person, also between two commands, and the windows can belong to different people. It holds for commands that only read as well, and also when all windows are of one profile. It is a change that breaks scripts which relied on the window in front.

A target is any of the target flags, `--profile` and `--window 1` among them, or a preferred profile (capability `preferred-profile`). With one window nothing changes for a command without a target but that it fails when Safari does not answer the question below. A window without a tab, such as that of Safari's settings, is not counted; when it is in front, `tabs`, `tab <n>` and `tab new` work on the one with tabs. What this specification and others say of a command without a target is about one window.

These commands are not refused, a closed list:

- `documents`, `dialog list` and `dialog dismiss`, which are about every window until one is named;
- `is dialog`, which names in its answer the window it is about, and asks Accessibility only: the question about the windows goes to Safari, which may not answer while a dialog is open;
- `open --new-window --allow-unscoped-window`, which says that any profile will do;
- `save-pdf` and `pdf-cache get`, which refuse a missing selection themselves;
- `wait <ms>` for a time alone, and the commands that ask Safari for no page: `bookmarks`, `cloud-tabs`, `config`, `daemon`, `downloads`, `history`, `mcp`, `pdf-cache list`, `script list`, `script save`, `script show`, `self-update`, `settings show`, `setup` and the help;
- `exec` and `script run`: each step is refused or not for itself, with the target flags that it gets from the run.

`open <url>` is refused also when a tab with this very address is open, because that tab can be another person's. `open --new-window` is refused because Safari picks the profile of the new window, which can be another person's too.

The ids of the windows SHALL be asked for once, before anything else is sent to Safari, with one short question, and the windows are read only when there are several, that of the settings among them. With one window it is asked no more, so one that opens after the question is not seen: whoever cannot accept that names the window. When there were several, the second reading SHALL NOT take the refusal back because a window closed in between, also when another opened in its place: the one that is left may not be the one that was in front. It takes it back only when all windows are still there, by their ids, and at most one has a tab; a window that has no id the second time counts as gone. When Safari does not answer either question, or not with the id of each window, the command SHALL fail with that error. The error of a refusal SHALL list each window, at most twelve, with `--window-id` and its id, whether it is in front, its profile as `documents` reads it (which is the beginning of a title in the rare case that a title with a separator changes in each of three readings) and how many tabs it has. A window without an id gets no flag, because its position is that of another window after the next click. It SHALL name only ways that the command takes: `--url` not for `tabs`, `tab <n>`, `tab new` and `open <url>`, but for `tab focus` and `open --replace-tab`; for `open <url>` `--new-tab` with the flag of a window, because the flag alone puts the page in the place of another; for `open --new-window` `--new-tab` in its place, `--profile` with `--allow-hid`, and `--allow-unscoped-window`. It SHALL NOT hold a title or an address: a program that is to stay in one profile would get those of the others.

#### Scenario: Several windows need a target

- **WHEN** a command names no target
- **THEN** it runs when Safari has one window with tabs, and does nothing and fails when it has several

##### Example: each command without a target

- **GIVEN** three windows
- **WHEN** one of the commands runs that work on the page or the window in front, such as `click "#a"`, `get url`, `screenshot a.png`, `tabs`, `tab new`, `open <url>`, or this with `--new-tab`, `--replace-tab` or `--new-window`
- **THEN** it fails, and Safari was asked only which windows there are

##### Example: a target, or one window

| Windows | Command | Runs |
|---|---|---|
| three | `click "#a"` | no |
| three | `click "#a"` with `--window 1`, `--window-id 5822`, `--url work.example/b1`, `--profile Work` or `--document 1` | yes, and the short question about the windows is not asked |
| three | `click "#a"` with the preferred profile `Work` | yes, in the first window of `Work` |
| one in front, and the one of the settings | `click "#a"` | yes |
| the one of the settings in front, and window 4711 with tabs | `tabs`, `tab 1`, `tab new` | yes, in window 4711 |
| two of `Home` | `get url` | no |
| three | `open <url> --new-window --allow-unscoped-window`, `documents` | yes |

##### Example: the list of windows in the error

- **WHEN** `get url` is refused with a window of `Home` in front, with three tabs, and one of `Work` with one tab
- **THEN** the error has the lines `--window-id 4711  (in front, profile "Home", 3 tabs)` and `--window-id 6933  (profile "Work", 1 tab)`
- **AND** no title and no address of a page

##### Example: what the error advises

| Command | Advised | Not advised |
|---|---|---|
| `tabs`, `tab 2` | the flag of a window, `--profile` | `--url` |
| `open <url>`, `open <url> --new-tab` | `--new-tab` with the flag of a window, `--profile` | the flag alone |
| `open <url> --new-window` | `--new-tab` in its place, `--allow-hid`, `--allow-unscoped-window` | |
| `get url`, `open <url> --replace-tab` | the flag of a window, `--url`, `--profile` | |

##### Example: Safari does not answer

- **WHEN** one of the two questions about the windows ends with a timeout
- **THEN** the command fails with that error and nothing else is sent

##### Example: the steps of a script

- **WHEN** a script without a target has the steps `click "#a"` with `onError: continue`, `click "#a" --window-id 4711`, a window of `Home`, and `documents`
- **THEN** the first has the error `windowNotNamed`, and the others run
- **AND** with `exec --profile Home` all three run
- **AND** step by step, where each step has a process of its own, the first has the code that every failure of such a process has, `appleScriptFailed`, with the text of the refusal

##### Example: the number of windows changes

- **WHEN** Safari names two windows, and one of them closes before `close` reads them, also when that of the settings opens then
- **THEN** `close` fails, says that Safari did not account for all windows, and closes nothing
- **AND** it fails as well when the answer is not a list of ids

##### Example: open under a preferred profile

- **GIVEN** the preferred profile `Work`, and `https://home.example/1` open in a window of `Home` only
- **WHEN** `open https://home.example/1` runs, also with `--foreground` or `--new-tab`
- **THEN** the page is opened in a new tab of a window of `Work`, and nothing is sent to the window of `Home`
- **AND** when no window belongs to the preferred profile the command fails and opens nothing

---
### Requirement: A tab that stays open after close

Safari takes the close of a tab whose window has a dialog, and carries it out when the dialog is answered. So `close` SHALL ask Safari, in the same script and for one second at most, what became of the tab. The command succeeds when the window, named by its id, has fewer tabs than before and no tab at all, or the address of the tab, compared with its case, is there less often than before; when Safari answers that there is no such window (-1728 or -1719) to the question for the number of tabs; and for a window without an id, which cannot be asked about. When none of these holds, or Safari gives no answer or another error, the command SHALL fail: the error SHALL name the tab and the window, SHALL say that it is not known whether the tab was closed, that a dialog can keep it and that it can close later, and SHALL name `dialog list --window-id` with the id of the window (#595). The tab SHALL NOT be closed a second time. The addresses SHALL be read right before the close and SHALL stay in the script; when they cannot be read, or not all of them, the close SHALL be sent all the same and the number of tabs alone decides. The other tabs SHALL NOT be compared, because one that loads or closes meanwhile says nothing about this one. Safari gives a tab no identity to ask for, so two things count as the tab, a closed list: another tab with the same address that closes within that second, and another tab that closes while this one goes to another address. An answer of the script that is not one of its own, that names another window or tab, or that does not come (a timeout, a lost connection) SHALL count as not known, never as closed. The noted position of a tab that was opened behind (non-interference, "What the person is looking at stays") SHALL count as not known from then on when it is that tab or one behind it in the window, so that a command without a target changes nothing until a tab is named. When the number of tabs changed and the tab is still there, or the script itself gave no answer, that SHALL hold for every noted tab of that window, and for those of all windows only when the id of the window is not known.

#### Scenario: A dialog keeps the tab

- **WHEN** `close` was sent and the window has as many tabs as before
- **THEN** the command fails and says so

##### Example: what close says

- **GIVEN** window 5822 with a dialog, which keeps its tabs
- **WHEN** `close --window-id 5822`, `close --window-id 5822 --tab-in-window 2` or `close --url work.example/a2` runs
- **THEN** the error says that it is not known that Safari closed tab 1, or tab 2, of window id 5822, and names `safari-browser dialog list --window-id 5822`
- **AND** one close was sent

##### Example: how long it is waited for

- **WHEN** the script of `close` is made, for a window named by its id, by its position or as the front window
- **THEN** it reads the id of the window and the addresses of its tabs before it closes, and asks 20 times at most, 0.05 seconds apart, by the id

##### Example: what counts as closed

| Tabs before | Answer of Safari | Closed |
| ----------- | ---------------- | ------ |
| 2 | 1 tab, with the address of the other one, or with a new address | yes |
| 2 | 1 tab, with the address of this one, for one second | not known |
| 2 with the same address | 1 tab with that address | yes |
| 2, one without an address | 1 tab, this one is not there | yes |
| 3 | 1 tab, this one is not there | yes |
| 1 | no tab | yes |
| 2, whose addresses could not be read before the close | 1 tab | yes |
| 2 | 1 tab, and an error to the question for the addresses, for one second | not known |
| 2 | 2 or 3 tabs, for one second | not known |
| 2 | error -1728 or -1719 | yes |
| 2 | no answer for one second (error -1712), after which it is not asked again | not known |
| 2 | error -609, for one second | not known |
| 2, in a window without an id | it is not asked | yes |

##### Example: the tab that was opened behind

- **GIVEN** a note that tab 1, 2 or 3 of window 5822 was opened last, and one for window 4711
- **WHEN** `close --window-id 5822 --tab-in-window 2` fails so
- **THEN** the note keeps tab 1, and for tab 2 and tab 3 it has no position any more; the one for window 4711 stays

##### Example: an answer that proves nothing

- **GIVEN** window 5822 and its tab 2
- **WHEN** the script of `close` answers nothing, `OK`, `5822,2`, `4711,2,closed` or `5822,1,closed`, or ends with a timeout or a lost connection
- **THEN** the error says that it is not known that Safari closed the tab, and no second close is sent

##### Example: which notes are lost

- **GIVEN** a note for tab 1 of window 5822 and one for window 4711
- **WHEN** the close of tab 2 of window 5822 answers that the tabs changed and the tab is still there
- **THEN** the note for window 5822 has no position any more, and the one for window 4711 stays

---
### Requirement: No script in the arguments of a process

The arguments of a process can be read by the other programs of the same person while it runs. A script can hold the address of a tab, with a token in it, the code that was given to `js`, or the path of a file. So a script that is not the same for everybody SHALL be given to `osascript` on its standard input, and SHALL NOT be in its arguments (#590). The request of `upload --native` to its worker process, which has the address of the tab, the selector and the path of the file, SHALL be given on standard input as well, and only a worker that was started by this program SHALL read it. A script with a NUL character SHALL be refused. What the script answers, its errors and its time limit SHALL be the same as before. A script may be longer than the arguments of a process can be.

Only these scripts MAY be arguments, because they hold nothing of the person: the name and the size of the front window for `screenshot`, whether System Events answers, and whether a tab is the current one of its window. This is a closed list. What was typed on the command line, and a step of `exec` or `script run` that runs as a command of its own, is in the arguments of that command, and this requirement does not change it.

#### Scenario: The list of processes while a script runs

- **WHEN** a command runs a script without the daemon
- **THEN** the arguments of `osascript` have nothing of the script

##### Example: each way to run a script

- **GIVEN** a script that asks for the arguments of the process that runs it
- **WHEN** it is run as an ordinary script, as one that lists the windows, and as one of a file dialog
- **THEN** the arguments are `/usr/bin/osascript -`, with `-s s` before the `-` for the second

##### Example: the worker of an upload

- **GIVEN** a request with the address `x?token=SECRET`
- **WHEN** the worker is started
- **THEN** its arguments are its name and the identity of the program, and it reads the request from standard input

##### Example: what comes back

- **GIVEN** a script that returns a text with blanks at its end, with accents in both forms, or of 3,000,000 characters
- **WHEN** it is run
- **THEN** the text comes back as it is, and an error of a script comes back with its text and its number
