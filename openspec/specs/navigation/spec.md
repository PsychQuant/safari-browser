# navigation Specification

## Purpose

TBD - created by archiving change 'phase1-core-cli'. Update Purpose after archive.

## Requirements

### Requirement: Open URL in current tab

The system SHALL open a given URL in Safari. The default behavior SHALL be focus-existing: if any Safari tab's URL exactly matches the requested URL, the command SHALL use that existing tab. Otherwise, the command SHALL open the URL in a new tab of the front window. Without `--foreground` nothing comes to the front: the new tab is made behind the current one, and an existing tab is made the current one only in a window that is not the front one ("What the person is looking at stays" in the `non-interference` spec, #494). With `--foreground` the page is shown: a new tab becomes the current one and its window and Safari come to the front, a tab that was navigated likewise, and an existing tab is revealed using the spatial interaction gradient defined in the `non-interference` spec (layer 1 Safari to the front / layer 2 tab-switch / layer 3 window raise / layer 4 cross-Space new-tab). With `--profile` and no targeting flag, only that profile's windows SHALL be searched, and the new tab SHALL be opened in that profile's front window: the flag names whose windows, not which tab (#360).

When the caller supplies `--replace-tab`, the command SHALL instead navigate the current tab of the front window (with `--profile`, of that profile's front window) to the requested URL via `do JavaScript "window.location.href=..."`, ignoring any matching existing tab. Without a flag that names a tab it is a command that changes the page in front, so it fails after a page was opened behind that one ("What the person is looking at stays"). The front window is the one that is in front when the command looks for it, before anything is shown: it is read once, by its id, so that the window looked at for a dialog is the one navigated; when that id cannot be read, the front window at each step is used. With the id, the tab is navigated first and, with `--foreground`, shown last, as for a window named by its id. When the caller supplies any of the targeting flags (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window`, `--window-id`, `--tab`, `--document`, `--tab-in-window`), with or without `--profile`, the command SHALL navigate the resolved target tab via `do JavaScript "window.location.href=..."` regardless of focus-existing considerations; the targeting flags explicitly select which tab to modify.

When no Safari window exists, the system SHALL create a new document with no target flag, with `--replace-tab`, and with `--window <n>`. With any other target flag (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window-id`, `--tab`, `--document`, `--window <n> --tab-in-window <m>`) or `--profile`, the command SHALL fail with a document-not-found error and no window SHALL be created. A target named by `--window-id`, resolved to a window id through `--profile`, or `--window <n>` (with or without `--tab-in-window <m>`) resolved to its window id at command start, SHALL be read before navigating, and with `--foreground` Safari SHALL be activated only after navigating. `--window <n>` resolves to an id only when window `n` exists when the command starts (see document-targeting, "Window number resolved to its id at command start"); when no Safari window exists then, it keeps its position and the system SHALL create a new document as above. A window that existed at command start and closed before the navigation SHALL make the command fail with a document-not-found error, and no window SHALL be created.

When `--url <substring>` is used with `open` and more than one tab matches, the command SHALL fail-closed with `ambiguousWindowMatch` unless `--first-match` is supplied (per the unified fail-closed policy in `document-targeting`).

A navigation of a tab SHALL NOT be made while its window is known to have a dialog (`blocking-dialog-probe`, "Native command warnings").

When several tabs match and `--foreground` is not given, the one in the window that is further in front is used, and within a window its current tab before an earlier one; the macOS Space of a window is not asked. The rest of this paragraph is for `--foreground`. When several tabs match, one that is not known to be in another macOS Space SHALL be focused before one that is; among those, the one in the window that is further in front; and within a window its current tab before an earlier one. When every matching tab is in another Space, a new tab is opened in the front window; with `--profile` it is that profile's front window, because a window of another profile would be the wrong identity. When that window is in another Space as well, no tab is opened there: a matching tab, one of that window before one of another, SHALL be made the current tab of its window, which SHALL NOT be raised, and stderr SHALL say that it is in another Space. The Space of a window is asked by the id the listing gave. A matching tab SHALL be made the current one of the window it was found in, by the id that the listing gave for that window, whether that window was in front or behind another one when the tabs were listed. A window that was behind in the same Space SHALL be raised only after that: raising renumbers the windows, and a switch that fails leaves the windows as they were, with no warning that one was raised. The tab is named by its position in that window: when it closed after the listing and another took its position, that one is focused. When the listing gave no id for the window, its position in the listing is used.

This requirement supersedes the earlier default of "navigate the front window's current tab" when no targeting flag was supplied; that behavior is now opt-in via `--replace-tab`.

#### Scenario: Open URL that is already open focuses existing tab

- **WHEN** Safari has a tab at `https://web.plaud.ai/` in window 2 (background window) and user runs `safari-browser open https://web.plaud.ai/ --foreground`
- **THEN** the system SHALL apply the spatial gradient: same-Space cross-window → switch window 2 to the matching tab, raise window 2, emit stderr warning
- **AND** SHALL NOT navigate the current tab of window 1 or create a duplicate tab

#### Scenario: Open URL that is not open creates new tab

- **WHEN** Safari has tabs but none matches `https://new.example/` and user runs `safari-browser open https://new.example/`
- **THEN** the system SHALL open a new tab navigated to `https://new.example/` in the front window, whose current tab stays the same
- **AND** the existing tabs SHALL NOT be modified

#### Scenario: --replace-tab preserves legacy behavior

- **WHEN** Safari has an existing tab at `https://web.plaud.ai/` (background) and user runs `safari-browser open --replace-tab https://web.plaud.ai/`
- **THEN** the system SHALL navigate the current tab of the front window to `https://web.plaud.ai/` via `do JavaScript window.location.href=...`
- **AND** SHALL NOT raise or focus the existing background tab

#### Scenario: Open URL in specific document by URL pattern

- **WHEN** Safari has two documents and user runs `safari-browser open --url plaud https://plaud.ai/upload`
- **AND** exactly one tab's URL contains the substring `plaud`
- **THEN** the system SHALL navigate that tab to `https://plaud.ai/upload` via `do JavaScript window.location.href=...`
- **AND** the other tab SHALL remain unchanged

#### Scenario: Open URL with --url matching multiple tabs fails closed

- **WHEN** Safari has two tabs both matching `--url plaud` and user runs `safari-browser open --url plaud https://plaud.ai/new` without `--first-match`
- **THEN** the command SHALL exit with `ambiguousWindowMatch` listing both matching tabs
- **AND** SHALL NOT navigate either tab

#### Scenario: Open URL in specific window

- **WHEN** user runs `safari-browser open --window 2 https://example.com`
- **THEN** the system SHALL navigate the current tab of window 2 to `https://example.com`
- **AND** window 1 SHALL remain unchanged

#### Scenario: Open URL in specific tab-in-window

- **WHEN** window 1 has three tabs and user runs `safari-browser open --window 1 --tab-in-window 3 https://example.com`
- **THEN** the system SHALL navigate tab 3 of window 1 to `https://example.com`
- **AND** the other tabs of window 1 SHALL remain unchanged

#### Scenario: Target not found during open

- **WHEN** user runs `safari-browser open --url missing https://example.com`
- **AND** no tab URL contains the substring `missing`
- **THEN** the system SHALL exit with `documentNotFound` listing all available tabs
- **AND** no navigation SHALL occur

#### Scenario: No Safari window exists

- **WHEN** Safari is running but has zero windows
- **AND** user runs `safari-browser open https://example.com` (or with `--replace-tab` or `--window <n>`)
- **THEN** the system SHALL create a new Safari document at `https://example.com`

#### Scenario: A URL flag other than --url navigates the matching tab

- **WHEN** user runs `safari-browser open https://new.example/ --url-endswith "/report"` and exactly one tab's URL ends with `/report`
- **THEN** the system navigates that tab to `https://new.example/`
- **AND** no new tab is opened

#### Scenario: A URL flag that matches nothing fails

- **WHEN** user runs `safari-browser open https://new.example/ --url-exact https://nope.example/` and no tab has that URL
- **THEN** the command fails with a document-not-found error
- **AND** no tab is navigated and no tab or window is created

#### Scenario: Window id with no Safari window open

- **WHEN** user runs `safari-browser open https://new.example/ --window-id 4711` and Safari has no window
- **THEN** the command fails with a document-not-found error and no window is created

#### Scenario: Window number is read by id before navigating

- **WHEN** user runs `safari-browser open --window 2 https://example.com/b --foreground`
- **AND** window 2 exists when the command starts and has id 4711
- **THEN** the system reads `window id 4711` before navigating, navigates the current tab of that window, and activates Safari only after navigating
- **AND** no AppleScript sent after the id was read names `window 2`

#### Scenario: Window number whose window closes before the navigation

- **WHEN** user runs `safari-browser open --window 2 https://example.com/b`
- **AND** the window that was window 2 at command start closes before the navigation
- **THEN** the command fails with a document-not-found error naming window 2 and its window id
- **AND** no tab of the window now in position 2 is navigated and no window is created

#### Scenario: The front window is in another Space and has the page

- **WHEN** user runs `open --foreground` with an address that a tab of the front window shows, and that window is in another Space
- **THEN** no tab is made and the window is not raised
- **AND** the tab is the current one of its window, and stderr says in which window the page is and that it is in another Space

##### Example: the current tab and another one

- **GIVEN** window 101 is Safari's front window, its current tab shows `https://own.example/1`, and its second tab shows `https://own.example/2`
- **WHEN** `open https://own.example/1 --foreground` runs, and then `open https://own.example/2 --foreground`
- **THEN** the first sends no script that changes a tab, the second makes tab 2 the current one, and each prints one note
- **AND** when window 101 is in this Space, both bring Safari to the front, and neither prints a note

#### Scenario: Open URL with only a profile keeps the profile's current tab

- **WHEN** user runs `safari-browser open <url> --profile P` with no other targeting flag and without `--replace-tab`
- **THEN** no tab is navigated; a tab of P that shows the page is used, and the page is opened in a new tab of P otherwise. With `--foreground`, a tab in another macOS Space is used only when P's front window is in another Space too

##### Example: the page is not open

- **GIVEN** window 101 of the profile `個人` and window 202 of the profile `Work`, neither with a tab at `https://n.example/`
- **WHEN** user runs `safari-browser open https://n.example/ --profile Work`
- **THEN** a new tab at `https://n.example/` is made in window 202, and no tab is navigated

##### Example: the page is open there

- **GIVEN** the second tab of window 101, of the profile `個人`, shows `https://own.example/2`
- **WHEN** user runs `safari-browser open https://own.example/2 --profile 個人 --foreground`
- **THEN** that tab becomes the current one, Safari comes to the front, and no tab is made or navigated

##### Example: another profile has the page

- **GIVEN** `https://own.example/2` is open only in the profile `個人`
- **WHEN** user runs `safari-browser open https://own.example/2 --profile Work`
- **THEN** a new tab is made in window 202, and window 101 is left alone

##### Example: a window in another Space

- **GIVEN** the windows 202 and 303 of the profile `Work`, 202 in front, and the page open only in 303, which is in another Space
- **WHEN** user runs `safari-browser open <page> --profile Work --foreground`
- **THEN** a new tab is made in window 202, and window 303 is left alone

##### Example: open twice

- **GIVEN** the same windows, with the page open in both, and only 202 in another Space
- **WHEN** user runs `safari-browser open <page> --profile Work --foreground`
- **THEN** the tab in window 303 is focused, and no tab is made

##### Example: no window of the profile is here

- **GIVEN** the same windows, both in another Space, with the page open only in 303
- **WHEN** user runs `safari-browser open <page> --profile Work --foreground`
- **THEN** the tab is made the current one of window 303, no window is raised, and no tab is made
- **AND** that is so when it is the current one there already, and when it is behind another tab

##### Example: already where the new tab would go

- **GIVEN** the same windows, both in another Space, with the page open in both
- **WHEN** user runs `safari-browser open <page> --profile Work --foreground`
- **THEN** the tab is made the current one of window 202, which is not raised, and no tab is made

#### Scenario: --foreground brings the page to the front

- **WHEN** `open` or `tab new` runs with `--foreground`
- **THEN** the page is the current tab of its window when the command ends, and Safari is activated last

##### Example: every way to open one

- **GIVEN** window 101 in front and window 202 behind it
- **WHEN** a new address is opened alone, with `--new-tab`, with `--profile`, with `--window-id 202` or with `--url`, each with `--foreground`
- **THEN** one script activates Safari
- **AND** a page that the front window has in another tab is shown by a switch of the tab alone

---
### Requirement: Open URL in new tab

The system SHALL open a given URL in a new tab of the target window. When no target flag is provided, the system SHALL use the front window, and SHALL refuse the command when several windows are open (document-targeting, "Several windows need a target", #287). When `--window <n>` is provided, the system SHALL read the id of window `n` first and SHALL create the tab in the window with that id, so that another window that comes forward in between cannot get the tab. When `--window-id <id>` is provided, the system SHALL create the tab in the window with that id. The new tab is made behind the current one, and with `--foreground` it becomes the current one and its window and Safari come to the front (#494, #350). When `--profile <name>` is provided, the system SHALL create the tab in the window resolved within that profile using the window id from the same enumeration, and SHALL fail rather than use the front window when the resolution cannot name one window. A window named by `--window-id` or resolved to an id that no longer exists SHALL make the command fail without opening a tab elsewhere. With no Safari window open, `--window <n>` makes a new document, as `open` does without a flag. When the enumeration reports no window id for the profile's window (Safari answered `missing value` for the id, or the id of a window with no tabs could not be read), the system SHALL use that window's position, read first as for `--window <n>`. Other targeting flags (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab`, `--document`, `--tab-in-window`) SHALL be rejected for `open --new-tab` because "new tab" operates on a window, not on a document.

#### Scenario: New tab in front window

- **WHEN** user runs `safari-browser open https://example.com --new-tab` and one window is open
- **THEN** the system opens a new tab in the front window at `https://example.com`

#### Scenario: New tab in specific window

- **WHEN** user runs `safari-browser open --window 2 https://example.com --new-tab`
- **THEN** the system reads the id of window 2 first
- **AND** opens the new tab in the window with that id
- **AND** window 1 SHALL remain unchanged

#### Scenario: New tab in a window named by id

- **WHEN** user runs `safari-browser open --window-id 4711 https://example.com --new-tab`
- **THEN** the system opens the new tab in the window whose id is 4711
- **AND** Safari is not activated, and the current tab of window 4711 stays the same

#### Scenario: New tab in a profile's window

- **WHEN** user runs `safari-browser open --profile Work https://example.com --new-tab`
- **AND** two Safari windows are open, one of profile `Work` and one of another profile
- **THEN** the system opens the new tab in the `Work` window, named by the id read while resolving the profile

#### Scenario: New tab in a window that no longer exists

- **WHEN** user runs `safari-browser open --window-id 9999 https://example.com --new-tab`
- **AND** no Safari window has the id 9999
- **THEN** the command fails and no tab is opened in any window

#### Scenario: New tab rejects document-level targeting

- **WHEN** user runs `safari-browser open --url plaud https://example.com --new-tab`
- **THEN** the system SHALL reject the invocation with a validation error explaining that `--new-tab` only accepts `--window`, `--window-id` or `--profile`

---
### Requirement: Open URL in new window

The system SHALL open a URL in a new window when `--new-window` flag is provided. Without `--foreground` the window that was in front SHALL be put back in front of it (#494). Safari picks the profile of the new window, so with several windows open and no profile the system SHALL refuse the command (document-targeting, "Several windows need a target", #287) unless `--allow-unscoped-window` is given. `--new-window` with `--new-tab` SHALL be rejected with a usage error. Safari's AppleScript command for a new window has no profile selector, so when `--profile` is also given the system SHALL fail with a usage error before sending anything to Safari, open no window, and name the alternative (`open <url> --new-tab --profile <name>`, which opens the page in an existing window of that profile) and the two opt-in flags (#383, #321). With `--allow-hid` the system SHALL open the window in that profile through Safari's menu (capability `page-visibility`), and print a warning on stderr before it presses the menu. `--allow-hid` without both `--new-window` and `--profile`, or together with `--allow-unscoped-window`, SHALL be rejected with a usage error. With `--allow-unscoped-window` the system SHALL open the new window in whichever profile Safari picks and, when there is a `--profile` or a preferred profile, print a note on stderr saying that it was not applied. `--allow-unscoped-window` without `--new-window` SHALL be rejected with a usage error; without `--profile` it says that any profile will do (#287).

#### Scenario: New window flag

- **WHEN** user runs `safari-browser open https://example.com --new-window` and at most one window is open
- **THEN** a new Safari window is created with the given URL

#### Scenario: New window with a profile fails closed

- **WHEN** user runs `safari-browser open https://example.com --new-window --profile Work`
- **THEN** the command exits with non-zero status and no Safari window or tab is opened
- **AND** the error names `open <url> --new-tab --profile "Work"`, `--allow-hid` and `--allow-unscoped-window`

#### Scenario: New window with a profile, opted in

- **WHEN** user runs `safari-browser open https://example.com --new-window --profile Work --allow-unscoped-window`
- **THEN** a new Safari window is created with the given URL, in whichever profile Safari picks
- **AND** stderr contains a note that `--profile` was not applied

---
### Requirement: Navigate back

The system SHALL navigate the current tab to the previous page via JavaScript `history.back()`.

#### Scenario: Back navigation

- **WHEN** user runs `safari-browser back`
- **THEN** the current tab navigates to the previous page in history

---
### Requirement: Navigate forward

The system SHALL navigate the current tab to the next page via JavaScript `history.forward()`.

#### Scenario: Forward navigation

- **WHEN** user runs `safari-browser forward`
- **THEN** the current tab navigates to the next page in history

---
### Requirement: Reload page

The system SHALL reload the current tab via JavaScript `location.reload()`.

#### Scenario: Reload current page

- **WHEN** user runs `safari-browser reload`
- **THEN** the current tab reloads its content

---
### Requirement: Close current tab

The system SHALL close one tab in Safari with `close`. With no targeting flag the tab SHALL be the current tab of the front window. With a flag that names a window and no tab (`--window`, `--window-id` or `--profile`, without `--tab-in-window`) it SHALL be the current tab of that window at the moment the close script runs. With a flag that names a tab (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab`, `--document`, `--tab-in-window`) it SHALL be that tab, whether or not it is the current tab of its window.

`close` SHALL send one AppleScript that closes the tab, and that names the window and the tab as "Window-level commands act on the window they resolved" of document-targeting requires. `close` SHALL NOT make any tab current before it closes: when the tab it closes is a background tab, the current tab of that window is the same tab after the command as before it (#494). In that same AppleScript, before anything is closed, the command SHALL fail when Safari has no window and when the target window has no tab.

#### Scenario: Close tab

- **WHEN** user runs `safari-browser close`
- **THEN** the current tab of the front window is closed

#### Scenario: Close a background tab found by its URL

- **WHEN** window id 5822 has the tabs `https://work.example/a1` (current) and `https://work.example/a2`
- **AND** user runs `safari-browser close --url work.example/a2`
- **THEN** one AppleScript closes `tab 2 of window id 5822`
- **AND** `https://work.example/a1` is still the current tab of that window
- **AND** no AppleScript of the command makes another tab current

#### Scenario: Close in a window that has no tab

- **WHEN** user runs `safari-browser close --window-id 5822` and window id 5822 has no tab
- **THEN** the command fails with an error that says the window has no tabs
- **AND** nothing is closed

##### Example: which tab close closes

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Tab closed | Current tab of that window afterwards |
| --- | --- | --- |
| `close` | tab 1 of window 1 | Safari's choice |
| `close --window 2` | tab 1 of window id 5822 | Safari's choice |
| `close --url work.example/a2` | tab 2 of window id 5822 | tab 1, unchanged |
| `close --window-id 4711 --tab-in-window 3` | tab 3 of window id 4711 | tab 1, unchanged |
| `close --document 5` | tab 2 of window id 5822 | tab 1, unchanged |
| `close --url work.example/a2`, when tab 2 of window id 5822 shows `https://other.example/` by the time the close script runs | none; target-changed error | tab 1, unchanged |

##### Example: one behind the current tab

- **GIVEN** window 1 shows its first tab, and its second tab shows `https://own.example/2`
- **WHEN** user runs `safari-browser close --url own.example/2`
- **THEN** the script closes tab 2 of window 1, and no script changes the current tab

---
### Requirement: Open with a window id names a target

`open` without `--new-tab` SHALL treat `--window-id` as an explicit target: it SHALL navigate the targeted tab and SHALL NOT search for an existing tab with the same URL or open a new tab in the front window.

#### Scenario: Navigate the current tab of a window by id

- **WHEN** user runs `safari-browser open --window-id 4711 https://example.com/b`
- **THEN** the current tab of window 4711 navigates to `https://example.com/b`
- **AND** no new tab is opened in any window

---
### Requirement: Navigation away from a PDF is read back

When `open` navigates an existing tab with `do JavaScript` and the document it leaves reports the content type `application/pdf` or `text/pdf`, the system SHALL mark that document with a property whose name no other call has, and read from the document in that tab, not from the tab's URL property, whether it has the mark, until it does not or 5 seconds have passed. The last read SHALL begin when the 5 seconds have ended, unless an earlier one was still being answered then, and SHALL take the mark away. Each read is given until one second after the 5 seconds to answer, and one that begins later than the 5 seconds (the process was paused) one second of its own; an answer that comes later does not count. A read that was under way when the 5 seconds ended is not made again when it fails. The mark can stay until the document is replaced when the wait is cancelled, when the last read gets no answer (the page may or may not have run it), when it was not made because an earlier one was still being answered, when a read finds a document without the mark, because another tab came to the place, or when no read is made because the number of the tab or the id of its window cannot be read. A navigation that throws SHALL leave no mark. No read SHALL be made when the new address, as the page resolves it, has a fragment and is otherwise the PDF's (another place in the same document; an address that the page does not resolve to text is read back), when the document left is not a PDF, or when the navigation fell back to setting the tab's URL.

A document without the mark that began to load after the navigation SHALL end the wait without output, whatever its address. When it began SHALL be told by the time of an event that the page makes for the question, which counts from there, and is compared with the clock of this machine just before the navigation, less a tenth of a second; a global of the page named `performance` SHALL NOT change the answer (#539). A page that puts something else in the place of `document.createEvent` or `Date.now` can still give a wrong one. A document without the mark that began earlier, or that does not say when, SHALL end the wait with a note that it could not be checked, because the tab may have moved and another one be at its place (#464). When the last read still finds the mark, the system SHALL write one warning to stderr that says the tab still runs the PDF, shows the PDF's address without query or fragment, says that the new page may only be slow, and names `--new-tab`. When the last read gives no answer, or the PDF's document does not keep the mark, the system SHALL write a note that it could not be checked, and SHALL NOT say that the PDF stayed. The reads SHALL name the tab that the script navigated by its number and the id of its window, both read in that script when the target does not hold them, so that a tab or a window that comes to the front during the wait is not taken for the new page. When one of them cannot be read, no read is made and the note says so. A tab closed or opened to its left, or a tab moved, during the wait makes the reads look at another tab. That is noticed as said above, except when that tab too began to load after the navigation. In both cases the mark stays on the PDF's document until it is replaced. What the script answers SHALL hold the PDF's address only up to its `?` or `#`, because a daemon logs it. A wait that is cancelled SHALL end without an error, because the navigation is done. The exit status SHALL be the same in all these cases, and nothing is navigated again.

#### Scenario: A tab that shows a PDF keeps its document

- **WHEN** `open` navigates a tab that shows a PDF and the tab's document still has the mark when the wait ends
- **THEN** the command succeeds with one warning on stderr

##### Example: the old document answers

- **GIVEN** tab 2 of window id 7 showing `https://conf.example/program.pdf?token=SECRET`, whose document keeps its mark
- **WHEN** `safari-browser open https://conf.example/news --window-id 7 --tab-in-window 2` navigates that tab
- **THEN** the warning says that the tab still runs the PDF it showed before, `https://conf.example/program.pdf?…`, and names `--new-tab`

##### Example: another tab is shown meanwhile

- **GIVEN** window id 7, whose current tab 2 shows `https://conf.example/p.pdf` and keeps its document
- **WHEN** `safari-browser open https://conf.example/news --window-id 7` navigates it and the user goes to tab 3 during the 5 seconds
- **THEN** every read is of tab 2 of window id 7, and the warning is written

##### Example: the whole command

- **GIVEN** tab 2 of window id 7 showing `https://conf.example/p.pdf`, whose document stays
- **WHEN** user runs `safari-browser open https://conf.example/news --window-id 7 --tab-in-window 2`
- **THEN** stderr has the warning once, stdout is empty and the command succeeds

##### Example: each way to name the tab

- **GIVEN** window 1, whose id is 7 and whose current tab 2 shows `https://conf.example/p.pdf` and keeps its document, and an id that Safari tells before the navigation or only in it
- **WHEN** `open https://conf.example/news` navigates that tab, named by `--url p.pdf`, `--document 2`, `--window 1 --tab-in-window 2`, `--window 1` or `--replace-tab`, and another tab and another window come to the front during the 5 seconds
- **THEN** every read is of tab 2 of window id 7, and the warning is written

#### Scenario: A tab that shows a PDF goes to the page

- **WHEN** the tab's document has no mark before the wait ends, and it began to load after the navigation
- **THEN** the command succeeds and writes nothing

##### Example: a redirect is not a failure

- **GIVEN** a tab showing `https://conf.example/p.pdf`
- **WHEN** it is navigated to `https://conf.example/news` and the server sends it on to `https://login.example/`
- **THEN** nothing is written

##### Example: other pages are not read back

- **GIVEN** a tab showing a web page, or a PDF whose new address differs only after `#`
- **WHEN** it is navigated
- **THEN** nothing is read back

##### Example: a page with a global of that name

- **GIVEN** a tab that shows a PDF, and a new page whose script sets `performance` to a text
- **WHEN** the tab is navigated to it
- **THEN** it is the new page, and nothing is written

##### Example: the time that counts

- **GIVEN** a tab that shows a PDF, and Safari, which needs 0.4 s to list its tabs before the navigation and answers 0.3 s after the page got the new address
- **WHEN** the new page replaces the PDF, and it began to load when the page got the address
- **THEN** it is the new page, and nothing is written
- **AND** the time that a page is compared with is that of just before the navigation less 100 ms

#### Scenario: A tab that shows a PDF cannot be asked

- **WHEN** no read is answered before the wait ends, the PDF's document does not keep the mark, the number of the tab or the id of its window cannot be read, or the page at the place of the tab is not known to be the new one
- **THEN** the command succeeds with one note on stderr that does not say that the PDF stayed

##### Example: no answer, no mark

- **GIVEN** a tab showing `https://conf.example/p.pdf`
- **WHEN** it is navigated and every read fails, or the document already has a fixed property of the mark's name
- **THEN** the note says that it could not be checked, and which of the two it was

##### Example: another tab at its place

- **GIVEN** tab 2 of window id 7, which shows a PDF, and tab 3, whose page was loaded one second before the command began
- **WHEN** tab 2 is navigated and tab 1 is closed during the wait, so that the page of tab 3 is at place 2
- **THEN** the note says that the page at the place of the tab is not known to have loaded after the navigation, and nothing more is read

##### Example: its number cannot be read

- **GIVEN** the front window, whose current tab shows a PDF, while Safari does not tell the number of the tab or the id of the window
- **WHEN** `open https://conf.example/news --replace-tab` navigates it
- **THEN** the note says that it could not be read which tab it is, nothing is read back, and the PDF keeps its mark
