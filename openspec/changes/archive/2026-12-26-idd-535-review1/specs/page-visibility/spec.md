## MODIFIED Requirements

### Requirement: Reading commands say that a page is hidden

`js`, `snapshot`, `get text`, `get source`, `get html`, `get value`, `get attr`, `get count`, `get box` and `wait --js` SHALL ask the page for `document.visibilityState` in the same AppleScript as their first read, right after it and without a process of its own. When the state is `hidden` they SHALL print one warning on stderr for the command, naming the three causes: the tab is not the current one, the window is covered completely, or the display sleeps. Their stdout and exit status SHALL NOT change. A read that took more than 8 seconds, counted in whole seconds from before the first question to Safari, the one for the address included, or a time that cannot be told because the clock was put back meanwhile, SHALL NOT be followed by the question in the same AppleScript, so that the question does not cost what was read: with the at most 2 seconds of the question and of the look at the address after it, the script stays within the 15 seconds that a daemon gives it, unless it had to wait for its turn or Safari did not keep to those limits. A state that is not `hidden`, or cannot be read, SHALL NOT be reported. The question SHALL NOT take longer than 2 seconds. Only the texts `visible` and `hidden` count as a state: a page can replace the property. A read that answers nothing SHALL be warned about like any other. Between the read and the question the tab can lose its place to another one. A state SHALL count only when it can be tied to the page that was read; otherwise it is not known, and nothing is said. For an answer that is a text this is the address: the one at that place before the read, and before the check that the read relies on, has to be there after the question as well, in upper and lower case; `--url-regex` is checked by a script of its own before the one that reads, so there it is the address that the reading script finds, and the 8 seconds count from that script. So nothing is said when the code that was run changed the address, for a page without an address, or when another page with the same address came to that place, which is not noticed. When Safari answers `get text` or `get source` with something that is not a text (`missing value`), the page is not asked. Two commands ask in their own way: `wait --js` in the JavaScript of the poll itself, after the condition and in the same scope, so that the condition answers as it would without the question, and neither a property nor a condition that throws takes the other's answer with it; and `get count`, and `get value` when the value is not a text, in an AppleScript of its own and only there, because the state cannot go in front of a number without changing how it is printed. That AppleScript gets 2 seconds and asks at the place that was read, without looking the target up again, and only a page with the mark of such a read answers. What was read is printed before it, so it is asked also after a long read. The read leaves a mark in the page (`window.__sbr_visibility`), also when the selector is not one and the read throws, and the question takes it away and answers only where it is not older than ten seconds; it can be the mark that another such command left on another page at that place within that time. A mark that stays, because the command was ended in between, is removed as a result slot is. Of two such commands on one page at the same moment one can get no state. With `--large` or `--output`, `js` asks when it runs the code, not when it prepares the slot for the result, nor only when it reads the result back: the code may have left the page by then. A step that `exec` runs inside the daemon does not warn.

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

#### Scenario: The state cannot be tied to the page that was read

- **WHEN** another page can have answered the question, or the read took long
- **THEN** nothing is said about the state, and what was read is printed as it would be without the question

##### Example: another address, a long read

| Address before the read | after the question | The read took | A hidden page is named |
| --- | --- | --- | --- |
| `https://a.example/x` | the same | 8 seconds | yes |
| `https://a.example/x` | `https://a.example/X` | 0 seconds | no |
| `https://a.example/x` | `https://b.example/` | 0 seconds | no |
| none | none | 0 seconds | no |
| `https://a.example/x` | the same | 9 seconds | no, and the page is not asked |
| `https://a.example/x` | the same | less than none, the clock was put back | no |
| `https://a.example/x`, which Safari needs 9 seconds to give | the same | 0 seconds | no, and the page is not asked |

##### Example: the whole script

- **GIVEN** the scripts of `js` for a tab named by its place, for one named by its address and for the current tab, and those of `get text`
- **WHEN** the page is hidden, and the address after the question is the one of before the read, or `https://a.example/other`
- **THEN** the answer names the state `hidden` in the first case and none in the second, and has what was read in both
- **AND** each script notes the time before it asks Safari for anything, and the address before it reads the page, and before a check that the read relies on

##### Example: behind a number

- **GIVEN** a hidden page that `get count li`, `get value li` (a number) or `get count "["` (which throws) read
- **WHEN** the question comes to that page half a second later, eleven seconds later, or to another page
- **THEN** the answer is `hidden`, nothing, and nothing, and the mark is gone from the page that was read
- **AND** the question does not read the address of the page, which a daemon would log
- **AND** a mark that no question came for is removed as an abandoned result slot is, after ten minutes

##### Example: the question by itself

- **GIVEN** the script of the question at the end of a wait and after a number, and a page that answers `hidden`, `visible` or nothing
- **WHEN** it runs
- **THEN** the answer is `hidden`, `visible` and none, with the address of the page when it was asked for, and never with it after a number
- **AND** the address is asked for only when it is compared: not for a `wait --js` on a tab that is named by its position

##### Example: at the end of a wait

- **GIVEN** `wait --for-url never` on tab 53 of a window, whose address was `https://w1.example/53` at the last poll
- **WHEN** the wait times out and the page at that place is hidden
- **THEN** the error names the hidden page when its address is still that one, and does not when it is `https://b.example/`
- **AND** the same holds for the tab in front; when it had no address, the page has to have none either

#### Scenario: A command reads a page that is not known to be hidden

- **WHEN** the state is not `hidden`, or it could not be read
- **THEN** nothing is said about it

##### Example: visible, or no answer

- **GIVEN** a page that answers `visible`, and one that answers nothing
- **WHEN** `js` reads each of them
- **THEN** stderr is empty for both
