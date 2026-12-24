## MODIFIED Requirements

### Requirement: Reading commands say that a page is hidden

`js`, `snapshot`, `get text`, `get source`, `get html`, `get value`, `get attr`, `get count`, `get box` and `wait --js` SHALL ask the page for `document.visibilityState` in the same AppleScript as their first read, right after it and without a process of its own. When the state is `hidden` they SHALL print one warning on stderr for the command, naming the three causes: the tab is not the current one, the window is covered completely, or the display sleeps. Their stdout and exit status SHALL NOT change, with one exception: a read that used up nearly all of its time can fail because of the question. A state that is not `hidden`, or cannot be read, SHALL NOT be reported. The question SHALL NOT take longer than 2 seconds. Only the texts `visible` and `hidden` count as a state: a page can replace the property. A read that answers nothing SHALL be warned about like any other. Between the read and the question the tab can lose its place to another one, which then answers. When Safari answers `get text` or `get source` with something that is not a text (`missing value`), the page is not asked. Two commands ask in their own way: `wait --js` in the JavaScript of the poll itself, after the condition and in the same scope, so that the condition answers as it would without the question, and neither a property nor a condition that throws takes the other's answer with it; and `get count`, and `get value` when the value is not a text, in an AppleScript of its own and only there, because the state cannot go in front of a number without changing how it is printed. That AppleScript gets 2 seconds and asks at the place that was read, without looking the target up again, so a tab that took its place in between is the one that answers. With `--large` or `--output`, `js` asks when it runs the code, not when it prepares the slot for the result, nor only when it reads the result back: the code may have left the page by then. A step that `exec` runs inside the daemon does not warn.

#### Scenario: A command reads a hidden page

- **WHEN** a command of the list reads a tab whose page is hidden
- **THEN** stderr has one warning, and stdout has what the page gave

##### Example: js on a background tab

- **GIVEN** tab 53 of window 1 is not the current tab
- **WHEN** user runs `safari-browser js --window 1 --tab-in-window 53 "location.host"`
- **THEN** stdout is the host, and stderr has one line that begins with `Warning: the page is hidden:`

##### Example: a large result

- **GIVEN** `js --large "'__code'"` on tab 2 of a window
- **WHEN** the command runs
- **THEN** the first question is in the script that runs the code, whose answer is a text, so that the page is asked there

#### Scenario: A command reads a page that is not known to be hidden

- **WHEN** the state is not `hidden`, or it could not be read
- **THEN** nothing is said about it

##### Example: visible, or no answer

- **GIVEN** a page that answers `visible`, and one that answers nothing
- **WHEN** `js` reads each of them
- **THEN** stderr is empty for both
