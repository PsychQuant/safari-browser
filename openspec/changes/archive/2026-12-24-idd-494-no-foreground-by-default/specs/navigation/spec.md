## MODIFIED Requirements

### Requirement: Open URL in current tab

The system SHALL open a given URL in Safari. The default behavior SHALL be focus-existing: if any Safari tab's URL exactly matches the requested URL, the command SHALL use that existing tab. Otherwise, the command SHALL open the URL in a new tab of the front window. Without `--foreground` nothing comes to the front: the new tab is made behind the current one, and an existing tab is made the current one only in a window that is not the front one ("What the person is looking at stays" in the `non-interference` spec, #494). With `--foreground` the page is shown: a new tab becomes the current one and its window and Safari come to the front, a tab that was navigated likewise, and an existing tab is revealed using the spatial interaction gradient defined in the `non-interference` spec (layer 1 no-op / layer 2 tab-switch / layer 3 window raise / layer 4 cross-Space new-tab). With `--profile` and no targeting flag, only that profile's windows SHALL be searched, and the new tab SHALL be opened in that profile's front window: the flag names whose windows, not which tab (#360).

When the caller supplies `--replace-tab`, the command SHALL instead navigate the current tab of the front window (with `--profile`, of that profile's front window) to the requested URL via `do JavaScript "window.location.href=..."`, ignoring any matching existing tab. The front window is the one that is in front when the command looks for it, before anything is shown: it is read once, by its id, so that the window looked at for a dialog is the one navigated; when that id cannot be read, the front window at each step is used. With the id, the tab is navigated first and, with `--foreground`, shown last, as for a window named by its id. When the caller supplies any of the targeting flags (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window`, `--window-id`, `--tab`, `--document`, `--tab-in-window`), with or without `--profile`, the command SHALL navigate the resolved target tab via `do JavaScript "window.location.href=..."` regardless of focus-existing considerations; the targeting flags explicitly select which tab to modify.

When no Safari window exists, the system SHALL create a new document with no target flag, with `--replace-tab`, and with `--window <n>`. With any other target flag (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window-id`, `--tab`, `--document`, `--window <n> --tab-in-window <m>`) or `--profile`, the command SHALL fail with a document-not-found error and no window SHALL be created. A target named by `--window-id`, resolved to a window id through `--profile`, or `--window <n>` (with or without `--tab-in-window <m>`) resolved to its window id at command start, SHALL be read before navigating, and with `--foreground` Safari SHALL be activated only after navigating. `--window <n>` resolves to an id only when window `n` exists when the command starts (see document-targeting, "Window number resolved to its id at command start"); when no Safari window exists then, it keeps its position and the system SHALL create a new document as above. A window that existed at command start and closed before the navigation SHALL make the command fail with a document-not-found error, and no window SHALL be created.

When `--url <substring>` is used with `open` and more than one tab matches, the command SHALL fail-closed with `ambiguousWindowMatch` unless `--first-match` is supplied (per the unified fail-closed policy in `document-targeting`).

A navigation of a tab SHALL NOT be made while its window is known to have a dialog (`blocking-dialog-probe`, "Native command warnings").

When several tabs match and `--foreground` is not given, the one in the window that is further in front is used, and within a window its current tab before an earlier one; the macOS Space of a window is not asked. The rest of this paragraph is for `--foreground`. When several tabs match, one that is not known to be in another macOS Space SHALL be focused before one that is; among those, the one in the window that is further in front; and within a window its current tab before an earlier one. When every matching tab is in another Space, one in the window in which the new tab would be made SHALL be made the current tab there, because a new tab would only be a second one next to it; its window SHALL NOT be raised, and stderr SHALL say that it is in another Space. Otherwise the new tab is opened in the current Space's front window; with `--profile` it is opened in that profile's front window, wherever that is, because a window of another profile would be the wrong identity. The Space of a window is asked by the id the listing gave. A matching tab SHALL be made the current one of the window it was found in, by the id that the listing gave for that window, whether that window was in front or behind another one when the tabs were listed. A window that was behind in the same Space SHALL be raised only after that: raising renumbers the windows, and a switch that fails leaves the windows as they were, with no warning that one was raised. The tab is named by its position in that window: when it closed after the listing and another took its position, that one is focused. When the listing gave no id for the window, its position in the listing is used.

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
- **AND** when window 101 is in this Space, neither prints anything

#### Scenario: Open URL with only a profile keeps the profile's current tab

- **WHEN** user runs `safari-browser open <url> --profile P` with no other targeting flag and without `--replace-tab`
- **THEN** no tab is navigated; a tab of P that shows the page is used, and the page is opened in a new tab of P otherwise. With `--foreground`, a tab in another macOS Space is used only in P's front window

##### Example: the page is not open

- **GIVEN** window 101 of the profile `個人` and window 202 of the profile `Work`, neither with a tab at `https://n.example/`
- **WHEN** user runs `safari-browser open https://n.example/ --profile Work`
- **THEN** a new tab at `https://n.example/` is made in window 202, and no tab is navigated

##### Example: the page is open there

- **GIVEN** the second tab of window 101, of the profile `個人`, shows `https://own.example/2`
- **WHEN** user runs `safari-browser open https://own.example/2 --profile 個人 --foreground`
- **THEN** that tab becomes the current one, and no tab is made or navigated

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

### Requirement: Open URL in new tab

The system SHALL open a given URL in a new tab of the target window. When no target flag is provided, the system SHALL use the front window. When `--window <n>` is provided, the system SHALL read the id of window `n` first and SHALL create the tab in the window with that id, so that another window that comes forward in between cannot get the tab. When `--window-id <id>` is provided, the system SHALL create the tab in the window with that id. The new tab is made behind the current one, and with `--foreground` it becomes the current one and its window and Safari come to the front (#494, #350). When `--profile <name>` is provided, the system SHALL create the tab in the window resolved within that profile using the window id from the same enumeration, and SHALL fail rather than use the front window when the resolution cannot name one window. A window named by `--window-id` or resolved to an id that no longer exists SHALL make the command fail without opening a tab elsewhere. With no Safari window open, `--window <n>` makes a new document, as `open` does without a flag. When the enumeration reports no window id for the profile's window (Safari answered `missing value` for the id, or the id of a window with no tabs could not be read), the system SHALL use that window's position, read first as for `--window <n>`. Other targeting flags (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab`, `--document`, `--tab-in-window`) SHALL be rejected for `open --new-tab` because "new tab" operates on a window, not on a document.

#### Scenario: New tab in front window

- **WHEN** user runs `safari-browser open https://example.com --new-tab`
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

### Requirement: Open URL in new window

The system SHALL open a URL in a new window when `--new-window` flag is provided. Without `--foreground` the window that was in front SHALL be put back in front of it (#494). Safari's AppleScript command for a new window has no profile selector, so when `--profile` is also given the system SHALL fail with a usage error before sending anything to Safari, open no window, and name the alternative (`open <url> --new-tab --profile <name>`, which opens the page in an existing window of that profile) and the two opt-in flags (#383, #321). With `--allow-hid` the system SHALL open the window in that profile through Safari's menu (capability `page-visibility`), and print a warning on stderr before it presses the menu. `--allow-hid` without both `--new-window` and `--profile`, or together with `--allow-unscoped-window`, SHALL be rejected with a usage error. With `--allow-unscoped-window` the system SHALL open the new window in whichever profile Safari picks and print a note on stderr saying that `--profile` was not applied. `--allow-unscoped-window` without both `--new-window` and `--profile` SHALL be rejected with a usage error.

#### Scenario: New window flag

- **WHEN** user runs `safari-browser open https://example.com --new-window`
- **THEN** a new Safari window is created with the given URL

#### Scenario: New window with a profile fails closed

- **WHEN** user runs `safari-browser open https://example.com --new-window --profile Work`
- **THEN** the command exits with non-zero status and no Safari window or tab is opened
- **AND** the error names `open <url> --new-tab --profile "Work"`, `--allow-hid` and `--allow-unscoped-window`

#### Scenario: New window with a profile, opted in

- **WHEN** user runs `safari-browser open https://example.com --new-window --profile Work --allow-unscoped-window`
- **THEN** a new Safari window is created with the given URL, in whichever profile Safari picks
- **AND** stderr contains a note that `--profile` was not applied

### Requirement: Close current tab

The system SHALL close the current tab in Safari, or the tab that a targeting flag names. A tab behind the current one SHALL be closed where it is, and not made the current one first (#494).

#### Scenario: Close tab

- **WHEN** user runs `safari-browser close`
- **THEN** the current tab is closed via AppleScript `close current tab`

##### Example: one behind the current tab

- **GIVEN** window 1 shows its first tab, and its second tab shows `https://own.example/2`
- **WHEN** user runs `safari-browser close --url own.example/2`
- **THEN** the script closes tab 2 of window 1, and no script changes the current tab
