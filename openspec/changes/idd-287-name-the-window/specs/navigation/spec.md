## MODIFIED Requirements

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
