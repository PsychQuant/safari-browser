## MODIFIED Requirements

### Requirement: Reading commands say that a page is hidden

`js`, `snapshot`, `get text`, `get source`, `get html`, `get value`, `get attr`, `get count`, `get box` and `wait --js` SHALL ask the page for `document.visibilityState` in the same AppleScript as their first read, right after it and without a process of its own. When the state is `hidden` they SHALL print one warning on stderr for the command, naming the three causes: the tab is not the current one, the window is covered completely, or the display sleeps. Their stdout and exit status SHALL NOT change. A state that is not `hidden`, or cannot be read, SHALL NOT be reported. The question SHALL NOT take longer than 2 seconds. Only the words `visible` and `hidden` count as a state: a page can replace the property. Two commands ask in their own way: `wait --js` in the JavaScript of the poll itself, so that asking takes nothing from its deadline, and neither a property nor a condition that throws takes the other's answer with it; and `get count`, and `get value` when the value is not a text, in an AppleScript of its own, because the state cannot go in front of a number without changing how it is printed. That AppleScript takes at most 2 seconds and asks at the place that was read, without looking the target up again, so a tab that took its place in between is the one that answers. With `--large` or `--output`, `js` asks when it runs the code, not when it prepares the slot for the result. A step that `exec` runs inside the daemon does not warn.

#### Scenario: A command reads a hidden page

- **WHEN** a command of the list reads a tab whose page is hidden
- **THEN** stderr has one warning, and stdout has what the page gave

##### Example: js on a background tab

- **GIVEN** tab 53 of window 1 is not the current tab
- **WHEN** user runs `safari-browser js --window 1 --tab-in-window 53 "location.host"`
- **THEN** stdout is the host, and stderr has one line that begins with `Warning: the page is hidden:`

#### Scenario: A command reads a page that is not known to be hidden

- **WHEN** the state is not `hidden`, or it could not be read
- **THEN** nothing is said about it

##### Example: visible, or no answer

- **GIVEN** a page that answers `visible`, and one that answers nothing
- **WHEN** `js` reads each of them
- **THEN** stderr is empty for both

### Requirement: documents gives the visibility of each tab

`documents --json` SHALL have `visibility` on every row: `visible`, `hidden` or `unknown`. A tab that is not the current one of its window is `hidden` without being asked, when the window has an id and the listing says which tab is the current one. The current tabs SHALL be asked in one AppleScript for all windows, with at most 1 second for each Apple event and at most 10 seconds in all; from 6 seconds on, or when the clock was put back meanwhile, no other window is asked, and the answers there are SHALL be kept; a window that is not known to be free of a dialog SHALL NOT be asked. A tab that did not answer, that is no longer the current one, or whose window has no id is `unknown`. The text listing SHALL ask only when a targeting flag or `--profile` is given, and then append `[hidden]` or `[visibility unknown]` to the rows of those states. Without any of these it SHALL run no JavaScript.

#### Scenario: documents gives the visibility of each tab

- **WHEN** user runs `safari-browser documents --json`
- **THEN** each element has `visibility`

##### Example: one script for all windows

- **GIVEN** window 71 whose current tab is its second and visible, window 72 whose only tab is hidden, and window 73 that does not answer
- **WHEN** user runs `safari-browser documents --json`
- **THEN** the first tab of window 71 is `hidden`, its second is `visible`, the tab of window 72 is `hidden` and the tab of window 73 is `unknown`
- **AND** one AppleScript asked all three windows
