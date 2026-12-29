# tab-management Specification

## Purpose

TBD - created by archiving change 'phase1-core-cli'. Update Purpose after archive.

## Requirements

### Requirement: List all tabs

The system SHALL list the open tabs of the target Safari window, printing each tab's index, title, and URL to stdout. In text output the title SHALL be escaped with `TerminalText.escaped`, the same escaping as the dialog field of the row: C0 controls (TAB, LF and CR included), DEL, C1 controls (U+0085 included), U+2028, U+2029, bidirectional controls, `"` and `\` are printed as escapes, so a title cannot start a new line or a new tab-separated field (#369); `--json` SHALL keep the title as Safari returned it. The default target SHALL be the front window when it is the only one; when the only other windows have no tab, as that of the settings, it is the one with tabs, also when one of them is in front; with several windows a command without a target is refused (document-targeting, "Several windows need a target", #287). When `--window <n>` is provided, the system SHALL list the tabs of window `n` instead. When `--window-id <id>` is provided, the system SHALL list the tabs of the window with that id, and SHALL fail with a document-not-found error when it does not exist or does not belong to `--profile`. When the window that `--window`, `--window-id` or `--profile` selected is not open, or is found to have closed before its tabs were read, the system SHALL fail with a document-not-found error, whether or not another window is still open, and SHALL NOT print an empty list for it (#362). The system looks for a closed window in two cases only: reading its tabs fails with an object-not-found error (-1719 or -1728), or the read finds no tabs; in either case it lists the windows again, and the window is found to have closed when it is not among them. A read that fails with any other error (a timeout, or a message without an error number) SHALL be reported as that error, because it is no evidence that the window closed, even if it did. When listing the windows again fails after a read that failed with object-not-found, the read's error SHALL be reported as it is, not the listing's; after a read that found no tabs there is no read error, and the listing's error is reported. A cancellation is reported as a cancellation. When the system had resolved the window to an id, the error SHALL name that id and the flags given. When no id was read for the selected window (no window `n` was open, the 1-second read of its id did not answer, or under `--profile` the window's enumeration record carries no id), the system resolves what was typed again: when that finds no such window, it fails with the ordinary miss for it, and when it finds one, the read's own error or empty result is reported, because nothing then shows that the selected window closed; the closed-window rule above does not cover this case. Without a target flag, the system SHALL read the id of that default window once and read its tabs by that id; when that read fails with object-not-found and the window is not among the windows listed again, the system SHALL fail with a document-not-found error naming `window id <id> (front window)` instead of reporting the raw AppleScript error (#367), and the rules above for other errors, a failed listing and a cancellation apply unchanged. When the front window was the last window open, the read finds no tabs and nothing is printed, as when Safari has no window; without a target flag, Safari having no window is not an error (scenario "No tabs open"). The tabs of the window SHALL be read with one AppleScript run whatever their number (#265), with the guard the window enumeration uses so that each row's title and URL belong to the same tab; a title or URL that Safari reports as `missing value` SHALL be listed as empty. Other targeting flags (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab`, `--document`, `--tab-in-window`) SHALL be rejected because "listing tabs" only makes sense at window granularity.

#### Scenario: List tabs of front window

- **WHEN** user runs `safari-browser tabs` with no target flag and one window is open
- **THEN** stdout contains a list of tabs of the front window with format `<index>\t<title>\t<url>` per line

#### Scenario: a title cannot print a field or a row

- **WHEN** a tab's title is `Real`, a TAB, `9`, a line feed and `Fake`
- **AND** user runs `safari-browser tabs`
- **THEN** that tab prints one line with three tab-separated fields, the title field being `Real\t9\nFake`
- **AND** `safari-browser tabs --json` gives that `title` with the TAB and the line feed unchanged

#### Scenario: List tabs of specific window

- **WHEN** user runs `safari-browser tabs --window 2`
- **AND** window 2 has three tabs
- **THEN** stdout contains exactly three lines, listing the tabs of window 2
- **AND** SHALL NOT include any tabs from window 1

#### Scenario: No tabs open

- **WHEN** user runs `safari-browser tabs` and Safari has no windows
- **THEN** stdout is empty and the CLI exits with zero status

#### Scenario: the selected window closes during the command

- **WHEN** user runs `safari-browser tabs --profile Work` (or `tabs --window 2`)
- **AND** the window it selected, whose id is 4711, closes before its tabs are read
- **THEN** the command fails with a document-not-found error naming `window id 4711` and the flags given, whether that window was the last one open or another window is still open
- **AND** it does not print an empty list or exit with zero status

#### Scenario: the front window closes during `tabs` with no flag

- **WHEN** user runs `safari-browser tabs` with no target flag
- **AND** the front window, whose id is 4711, closes before its tabs are read, and another window has opened since the command asked for the windows
- **THEN** the command fails with a document-not-found error naming `window id 4711 (front window)`, not a raw AppleScript -1728 error

#### Scenario: a read that times out is not a closed window

- **WHEN** user runs `safari-browser tabs --window-id 4711` (or `tabs --window 2`)
- **AND** reading the window's tabs times out
- **THEN** the command fails with the timeout, not with a document-not-found error, whether or not the window closed

#### Scenario: tabs rejects document-level targeting

- **WHEN** user runs `safari-browser tabs --url plaud`
- **THEN** the system SHALL reject the invocation with a validation error explaining that `tabs` only accepts `--window` or `--window-id`

#### Scenario: List tabs of a window by id

- **WHEN** user runs `safari-browser tabs --window-id 4711`
- **THEN** stdout lists the tabs of the window whose id is 4711

#### Scenario: A window with many tabs is read in one run

- **WHEN** user runs `safari-browser tabs --window-id 4711` and that window has 109 tabs
- **THEN** their titles and URLs are read with one AppleScript run, not one run per tab and property
- **AND** each line's title and URL are those of the same tab, and a title or URL that Safari reports as `missing value` is printed as empty

---
### Requirement: Switch to tab by index

The system SHALL switch the target Safari window's current tab to the tab at the given index. The default target SHALL be the front window when it is the only one; when the only other windows have no tab, as that of the settings, it is the one with tabs, also when one of them is in front; with several windows a command without a target is refused (document-targeting, "Several windows need a target", #287). When `--window <n>` is provided, the system SHALL operate on window `n`. When `--window-id <id>` is provided, the system SHALL operate on `window id <id>`, after checking that the window exists (and belongs to `--profile`, when given), and SHALL fail with a document-not-found error otherwise. With `--profile` and no window flag, the system SHALL operate on the profile's window by the id the enumeration read. With no target flag, the system SHALL read the id of that default window and operate on `window id <id>`; when the switch fails and that window is no longer open, the system SHALL fail with a document-not-found error naming `window id <id> (front window)` and SHALL NOT report an invalid tab index (#367). When no id is read (no window is open, or the 1-second read does not answer), the system SHALL operate on `front window`; the question about the windows, which comes before that, has to be answered. Flags that name a tab (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab`, `--document`, `--tab-in-window`) SHALL be rejected because the tab-switch operation changes UI state inside a window. The window SHALL NOT be raised and Safari SHALL NOT be activated unless `--foreground` is given (#494).

#### Scenario: Switch to valid tab in front window

- **WHEN** user runs `safari-browser tab 2`
- **THEN** Safari's front window switches to the tab at index 2

#### Scenario: Switch to tab in specific window

- **WHEN** user runs `safari-browser tab --window 2 3`
- **THEN** window 2's current tab becomes the tab at index 3
- **AND** window 1's current tab SHALL remain unchanged

#### Scenario: Invalid tab index

- **WHEN** user runs `safari-browser tab 99` and the target window has fewer than 99 tabs
- **THEN** the CLI exits with non-zero status and stderr contains an error message

#### Scenario: the front window closes before `tab <N>` switches

- **WHEN** user runs `safari-browser tab 2` with no target flag
- **AND** the front window, whose id is 4711, closes after its id is read and before the switch
- **THEN** the command fails with a document-not-found error naming `window id 4711 (front window)`, not an invalid tab index
- **AND** no other window's current tab is changed

#### Scenario: Switch to tab in a window by id

- **WHEN** user runs `safari-browser tab 3 --window-id 4711`
- **THEN** the current tab of window 4711 becomes its tab 3, addressed as `window id 4711`
- **AND** no other window is changed

---
### Requirement: Open new empty tab

The system SHALL open a new empty tab in the target Safari window. The default target SHALL be the front window; `--window <n>` overrides it, and its id SHALL be read first. `--window-id <id>` SHALL create the tab in `window id <id>`, after checking that the window exists (and belongs to `--profile`, when given). The tab is made behind the current one, and with `--foreground` it becomes the current one and its window and Safari come to the front (#494). With `--profile` and no window flag, the tab SHALL be created in the profile's window by the id the enumeration read. Flags that name a tab SHALL be rejected for this operation.

#### Scenario: New tab in front window

- **WHEN** user runs `safari-browser tab new`
- **THEN** a new tab is created in the front window, whose current tab stays the same

#### Scenario: New tab in specific window

- **WHEN** user runs `safari-browser tab --window 2 new`
- **THEN** a new tab is created in window 2, whose current tab stays the same

#### Scenario: New tab in a window by id

- **WHEN** user runs `safari-browser tab new --window-id 4711`
- **THEN** a new tab is created in window 4711, whose current tab stays the same
- **AND** Safari is not activated
