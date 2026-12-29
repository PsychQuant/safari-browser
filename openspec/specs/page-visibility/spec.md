# page-visibility Specification

## Purpose

Say when Safari does not draw a page, because its tab is in the background, its window is covered or the display sleeps, so that an old or empty read is not taken for the page; and open a window in a named profile.

## Requirements

### Requirement: Reading commands say that a page is hidden

`js`, `snapshot`, `get text`, `get source`, `get html`, `get value`, `get attr`, `get count`, `get box` and `wait --js` SHALL ask the page for `document.visibilityState` in the same AppleScript as their first read, right after it and without a process of its own. When the state is `hidden` they SHALL print one warning on stderr for the command, naming the three causes: the tab is not the current one, the window is covered completely, or the display sleeps. Their stdout and exit status SHALL NOT change. A read that took more than 8 seconds, counted in whole seconds from before the first question to Safari, the one for the address included, or a time that cannot be told because the clock was put back meanwhile, SHALL NOT be followed by the question in the same AppleScript, so that the question does not cost what was read: with the at most 2 seconds of the question and of the look at the address after it, the script stays within the 15 seconds that a daemon gives it, unless it had to wait for its turn or Safari did not keep to those limits. A state that is not `hidden`, or cannot be read, SHALL NOT be reported. The question SHALL NOT take longer than 2 seconds. Only the texts `visible` and `hidden` count as a state: a page can replace the property. A read that answers nothing SHALL be warned about like any other. Between the read and the question the tab can lose its place to another one. A state SHALL count only when it can be tied to the page that was read; otherwise it is not known, and nothing is said. For an answer that is a text this is the address: the one at that place before the read, and before the check that the read relies on, has to be there after the question as well, in upper and lower case; `--url-regex` is checked by a script of its own before the one that reads, so there it is the address that the reading script finds, and the 8 seconds count from that script. So nothing is said when the code that was run changed the address, for a page without an address, or when another page with the same address came to that place, which is not noticed. When Safari answers `get text` or `get source` with something that is not a text (`missing value`), the page is not asked. Two commands ask in their own way: `wait --js` in the JavaScript of the poll itself, after the condition and in the same scope, so that the condition answers as it would without the question, and neither a property nor a condition that throws takes the other's answer with it; and `get count`, and `get value` when the value is not a text, in an AppleScript of its own and only there, because the state cannot go in front of a number without changing how it is printed. That AppleScript gets 2 seconds and asks at the place that was read, without looking the target up again, and only a page with the mark of such a read answers. What was read is printed before it, so it is asked also after a long read. The read leaves a mark in the page (`window.__sbr_visibility`), also when the selector is not one and the read throws, and the question takes it away and answers only where it is not older than ten seconds; it can be the mark that another such command left on another page at that place within that time. A mark that stays, because the command was ended in between, is removed as a result slot is. Of two such commands on one page at the same moment one can get no state. With `--large` or `--output`, `js` asks when it runs the code, not when it prepares the slot for the result, nor only when it reads the result back: the code may have left the page by then. A step that `exec` runs inside the daemon does not warn, but for a `js` step: that one is the `js` command (requirement "`js` step result semantics match the CLI" of `script-exec`, #283).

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

---
### Requirement: wait names a hidden page at its timeout

`wait --js` SHALL ask for the state at each poll. When it times out and the last state it could read was `hidden`, the error SHALL say that the page was hidden and why that matters. `wait --for-url` reads an address and no page, so it SHALL ask once, when it times out, in the tab it looked at last; so SHALL a `wait --js` that never got a state, as with a condition that does not parse. That question takes at most 2 seconds, by which the command can end later. When the wait read an address, the answer SHALL count only from a page that has it; a tab that had none is one with an empty address. A `wait --js` on a tab that is not named by its address reads none: the page that is at the place then answers, which can be that of another tab when one to its left was closed since the last poll. `wait --for-url` prints no warning; the error says it. A wait that ends well SHALL NOT ask more than its polls do.

#### Scenario: wait times out on a hidden page

- **WHEN** the condition does not hold before the timeout and the page was hidden when it was last read
- **THEN** the timeout error says so

##### Example: the reason is in the error

- **GIVEN** a hidden page where `window.ready` stays false
- **WHEN** user runs `safari-browser wait --js "window.ready" --timeout 600`
- **THEN** the error begins with `Timeout after 600 ms` and says that the page was hidden when it was last read
- **AND** on a visible page the error does not mention it

##### Example: asked at the end

- **GIVEN** a hidden page whose address never matches, and a condition that does not parse (`window.ready;`)
- **WHEN** user runs `safari-browser wait --for-url never --timeout 600`, and `safari-browser wait --js "window.ready;" --timeout 600`
- **THEN** each asks for the state once, after its last poll, and its error says that the page was hidden when it was last read
- **AND** on a visible page, or when nothing is answered, the error does not mention it

---
### Requirement: documents gives the visibility of each tab

`documents --json` SHALL have `visibility` on every row: `visible`, `hidden` or `unknown`. A tab that is not the current one of its window is `hidden` without being asked, when the window has an id and the listing says which tab is the current one. The current tabs SHALL be asked in one AppleScript for all windows, with at most 1 second for each Apple event and at most 10 seconds in all; from 5 seconds on, so that the four events of the last window end in time, or when the clock was put back meanwhile, no other window is asked, and the answers there are SHALL be kept (a clock that is put back between two readings of it, unseen, can still lose them); a window that is not known to be free of a dialog SHALL NOT be asked, and that is not known without the Accessibility permission or in a locked session. A tab that did not answer, that is no longer the current one, or whose window has no id is `unknown`. A tab is known by its number in the window, and another tab can have that number after the listing; so the script SHALL give the address of the tab that answered, and a tab whose address is not the listed one, or that was listed without an address, is `unknown`. The text listing SHALL ask only when a targeting flag or `--profile` is given, and then append `[hidden]` or `[visibility unknown]` to the rows of those states. Without any of these it SHALL run no JavaScript.

#### Scenario: documents gives the visibility of each tab

- **WHEN** user runs `safari-browser documents --json`
- **THEN** each element has `visibility`

##### Example: one script for all windows

- **GIVEN** window 71 whose current tab is its second and visible, window 72 whose only tab is hidden, and window 73 that does not answer
- **WHEN** user runs `safari-browser documents --json`
- **THEN** the first tab of window 71 is `hidden`, its second is `visible`, the tab of window 72 is `hidden` and the tab of window 73 is `unknown`
- **AND** one AppleScript asked all three windows

##### Example: another tab at that number

- **GIVEN** window 73, whose only tab was listed with `https://d.example/`
- **WHEN** a tab with `https://e.example/` answers for it
- **THEN** the tab of window 73 is `unknown`

##### Example: no address

- **GIVEN** window 71, whose current tab was listed without an address
- **WHEN** a tab without an address answers for it
- **THEN** it is `unknown`

---
### Requirement: A new window in a profile is told by its id

`open <url> --new-window --profile P --allow-hid` SHALL press File > New Window > New P Window in Safari's menu, and open the URL in the window whose id was not there before and which belongs to P, once two listings in a row show it as the only one and no other was seen before it. When the id of a window that is already open cannot be read, nothing SHALL be pressed. Just before the press the ids of all windows SHALL be read once more, in one Apple event, and each of them counts as one that was there before: listing the windows with their tabs takes several, and a window that opened meanwhile is not in that list (#474). The labels known are the English and the Traditional Chinese ones. When the menu or its item is not found, nothing SHALL be pressed. The windows SHALL NOT be listed again after 30 seconds; the wait ends as soon as the window is told. A listing that fails because the windows changed meanwhile, which the new window does itself, SHALL count as one that shows nothing, and the windows are listed again. When no new window of P is seen twice in a row within the 30 seconds, when there is more than one, when the id of a window of P cannot be read, or when the windows cannot be listed for another reason, the URL SHALL NOT be opened anywhere and the error SHALL say which of these it was. When no answer from Safari's menu arrives, because it takes too long or because the daemon that was asked stops or its connection ends, the error SHALL say so, without naming slowness as the cause, and that it is not known whether the item was pressed; when the URL cannot be set on the window that was told, that it is not known whether the page was opened. Each of these errors SHALL say how to open the page in the window: by its id when exactly one new window was seen, also by a listing that ended after the 30 seconds, unless the id of another window of P could not be read then, and else by how to list the windows of P, with the ids of those that were open before the press, among them each window that opened while they were listed, whichever profile it belongs to, so that none of them is taken for it. It SHALL ask for the address with its `https://`, because `open <url> --window-id` gives the address to the page that the window shows. When the GUI session is locked or not available the command SHALL fail before it presses anything; it SHALL look once before it lists the windows and once more just before the press. The URL SHALL be given to the window as `open --new-window` gives it, not to the page that the window starts with: one without a scheme is not a path on that page's site. After that Safari SHALL be brought to the front, because a window that another app covers is hidden. A window of P that the user or a page opens at that moment, while the menu opens none or its window is listed later, cannot be told from the command's own.

#### Scenario: A window opens while the others are listed

- **WHEN** a window of the profile opens after its place in the list was read, and before the menu item is pressed
- **THEN** it is not taken for the window that the menu opens

##### Example: the menu opens none

- **GIVEN** window 101 (Work), and window 300 (Work) that opens while the windows are listed
- **WHEN** the item is pressed for Work and no window appears
- **THEN** the URL is opened nowhere, and the command fails after the 30 seconds
- **AND** the error names 101 and 300 as windows that were open before the press

#### Scenario: A new window is opened in a profile

- **WHEN** the menu item was pressed and one new window of the profile appeared
- **THEN** the URL is opened in that window, by its id

##### Example: the new window gets the page

- **GIVEN** windows 101 (Work) and 102 (Home)
- **WHEN** the item is pressed for Work, and the windows 299 (Home) and 300 (Work) appear
- **THEN** the URL is opened in window 300

##### Example: a busy machine

- **GIVEN** a press for Work after which window 300 (Work) comes 20 seconds later
- **WHEN** it is seen twice
- **THEN** the URL is opened in window 300 less than a second after it came

##### Example: an address without a scheme

- **GIVEN** a press for Work, after which window 300 (Work) appears
- **WHEN** the address is `b.example/x`
- **THEN** it is set on the current tab of window 300, no JavaScript is run in the page the window starts with, and Safari is brought to the front after it

#### Scenario: The windows change while they are listed

- **WHEN** the new window comes while the windows are being listed, and that listing cannot be used
- **THEN** the windows are listed again, and the URL is opened in the new window once it is seen twice

##### Example: one listing that cannot be used

- **GIVEN** a press for Work, after which the first listing fails with the error -1719, or because one window was read twice
- **WHEN** the next two listings show window 300 (Work)
- **THEN** the URL is opened in window 300

#### Scenario: The new window cannot be told

- **WHEN** the item is not found, or not exactly one new window of the profile appears
- **THEN** the command fails and the URL is not opened

##### Example: no item, no window, two windows

- **GIVEN** a menu without an item for Work, a press after which only a Home window appears, and one after which two Work windows appear
- **WHEN** user runs the command for each
- **THEN** each fails with its own message, and no window is navigated

##### Example: a window that was seen once

- **GIVEN** a press for Work after which window 300 (Work) comes just before the 30 seconds end
- **WHEN** they end
- **THEN** the command fails, the URL is not opened, and the error names `--window-id 300`

##### Example: one without an id in a listing that ends late

- **GIVEN** window 101 (Work) before a press for Work, and a listing that ends after the 30 seconds
- **WHEN** it shows 101, 300 and a window of Work whose id cannot be read, or 300 was seen before and it shows 101 and that window
- **THEN** the error does not name 300 and says how to list the windows of Work

##### Example: how to find it

- **GIVEN** windows 101 and 102 (Work) that were open before the press
- **WHEN** no new window is seen, several are, an id cannot be read, the windows cannot be listed, or the menu does not answer
- **THEN** the error names `documents --profile 'Work' --json`, the ids 101 and 102 as the old ones, `--window-id <id>`, and `https://`
- **AND** when window 300 was seen and then the windows cannot be listed, or the URL cannot be set, the error names `--window-id 300`

##### Example: no answer from the menu

- **GIVEN** a press for Work whose script takes more than 15 seconds, whose daemon stops, or whose connection to the daemon ends
- **WHEN** the command gives up
- **THEN** the error says that no answer from Safari's menu arrived and gives that reason, and does not say that the menu was slow when it was not

##### Example: one with an id and one without

- **GIVEN** a press for Work after which window 300 (Work) and a window of Work whose id cannot be read are listed
- **WHEN** the command gives up
- **THEN** the error does not name window 300, and says how to list the windows of Work
