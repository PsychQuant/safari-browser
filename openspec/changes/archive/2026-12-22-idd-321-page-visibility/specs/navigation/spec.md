## MODIFIED Requirements

### Requirement: Open URL in new window

The system SHALL open a URL in a new window when `--new-window` flag is provided. Safari's AppleScript command for a new window has no profile selector, so when `--profile` is also given the system SHALL fail with a usage error before sending anything to Safari, open no window, and name the alternative (`open <url> --new-tab --profile <name>`, which opens the page in an existing window of that profile) and the two opt-in flags (#383, #321). With `--allow-hid` the system SHALL open the window in that profile through Safari's menu (capability `page-visibility`), and print a warning on stderr before it presses the menu. `--allow-hid` without both `--new-window` and `--profile`, or together with `--allow-unscoped-window`, SHALL be rejected with a usage error. With `--allow-unscoped-window` the system SHALL open the new window in whichever profile Safari picks and print a note on stderr saying that `--profile` was not applied. `--allow-unscoped-window` without both `--new-window` and `--profile` SHALL be rejected with a usage error.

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
