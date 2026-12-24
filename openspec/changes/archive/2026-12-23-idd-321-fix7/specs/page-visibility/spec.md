## MODIFIED Requirements

### Requirement: documents gives the visibility of each tab

`documents --json` SHALL have `visibility` on every row: `visible`, `hidden` or `unknown`. A tab that is not the current one of its window is `hidden` without being asked, when the window has an id and the listing says which tab is the current one. The current tabs SHALL be asked in one AppleScript for all windows, with at most 1 second for each Apple event and at most 10 seconds in all; from 6 seconds on, or when the clock was put back meanwhile, no other window is asked, and the answers there are SHALL be kept (a clock that is put back between two readings of it, unseen, can still lose them); a window that is not known to be free of a dialog SHALL NOT be asked, and that is not known without the Accessibility permission or in a locked session. A tab that did not answer, that is no longer the current one, or whose window has no id is `unknown`. A tab is known by its number in the window: when tabs moved after the listing, another tab can have the number of the listed one and answer for it. The text listing SHALL ask only when a targeting flag or `--profile` is given, and then append `[hidden]` or `[visibility unknown]` to the rows of those states. Without any of these it SHALL run no JavaScript.

#### Scenario: documents gives the visibility of each tab

- **WHEN** user runs `safari-browser documents --json`
- **THEN** each element has `visibility`

##### Example: one script for all windows

- **GIVEN** window 71 whose current tab is its second and visible, window 72 whose only tab is hidden, and window 73 that does not answer
- **WHEN** user runs `safari-browser documents --json`
- **THEN** the first tab of window 71 is `hidden`, its second is `visible`, the tab of window 72 is `hidden` and the tab of window 73 is `unknown`
- **AND** one AppleScript asked all three windows
