## MODIFIED Requirements

### Requirement: A tab that stays open after close

Safari takes the close of a tab whose window has a dialog, and carries it out when the dialog is answered. So `close` SHALL ask Safari, in the same script and for one second at most, what became of the tab. The command succeeds when the window, named by its id, has fewer tabs than before and no tab at all, or the address of the tab, compared with its case, is there less often than before; when Safari answers that there is no such window (-1728 or -1719) to the question for the number of tabs; and for a window without an id, which cannot be asked about. When none of these holds, or Safari gives no answer or another error, the command SHALL fail: the error SHALL name the tab and the window, SHALL say that it is not known whether the tab was closed, that a dialog can keep it and that it can close later, and SHALL name `dialog list --window-id` with the id of the window (#595). The tab SHALL NOT be closed a second time. The addresses SHALL be read right before the close and SHALL stay in the script; when they cannot be read, or not all of them, the close SHALL be sent all the same and the number of tabs alone decides. The other tabs SHALL NOT be compared, because one that loads or closes meanwhile says nothing about this one. Safari gives a tab no identity to ask for, so two things count as the tab, a closed list: another tab with the same address that closes within that second, and another tab that closes while this one goes to another address. An answer of the script that is not one of its own, that names another window or tab, or that does not come (a timeout, a lost connection) SHALL count as not known, never as closed. The noted position of a tab that was opened behind (non-interference, "What the person is looking at stays") SHALL count as not known from then on when it is that tab or one behind it in the window, so that a command without a target changes nothing until a tab is named. When the number of tabs changed and the tab is still there, or the script itself gave no answer, that SHALL hold for every noted tab of that window, and for those of all windows only when the id of the window is not known.

#### Scenario: A dialog keeps the tab

- **WHEN** `close` was sent and the window has as many tabs as before
- **THEN** the command fails and says so

##### Example: what close says

- **GIVEN** window 5822 with a dialog, which keeps its tabs
- **WHEN** `close --window-id 5822`, `close --window-id 5822 --tab-in-window 2` or `close --url work.example/a2` runs
- **THEN** the error says that it is not known that Safari closed tab 1, or tab 2, of window id 5822, and names `safari-browser dialog list --window-id 5822`
- **AND** one close was sent

##### Example: how long it is waited for

- **WHEN** the script of `close` is made, for a window named by its id, by its position or as the front window
- **THEN** it reads the id of the window and the addresses of its tabs before it closes, and asks 20 times at most, 0.05 seconds apart, by the id

##### Example: what counts as closed

| Tabs before | Answer of Safari | Closed |
| ----------- | ---------------- | ------ |
| 2 | 1 tab, with the address of the other one, or with a new address | yes |
| 2 | 1 tab, with the address of this one, for one second | not known |
| 2 with the same address | 1 tab with that address | yes |
| 2, one without an address | 1 tab, this one is not there | yes |
| 3 | 1 tab, this one is not there | yes |
| 1 | no tab | yes |
| 2, whose addresses could not be read before the close | 1 tab | yes |
| 2 | 1 tab, and an error to the question for the addresses, for one second | not known |
| 2 | 2 or 3 tabs, for one second | not known |
| 2 | error -1728 or -1719 | yes |
| 2 | no answer for one second (error -1712), after which it is not asked again | not known |
| 2 | error -609, for one second | not known |
| 2, in a window without an id | it is not asked | yes |

##### Example: the tab that was opened behind

- **GIVEN** a note that tab 1, 2 or 3 of window 5822 was opened last, and one for window 4711
- **WHEN** `close --window-id 5822 --tab-in-window 2` fails so
- **THEN** the note keeps tab 1, and for tab 2 and tab 3 it has no position any more; the one for window 4711 stays

##### Example: an answer that proves nothing

- **GIVEN** window 5822 and its tab 2
- **WHEN** the script of `close` answers nothing, `OK`, `5822,2`, `4711,2,closed` or `5822,1,closed`, or ends with a timeout or a lost connection
- **THEN** the error says that it is not known that Safari closed the tab, and no second close is sent

##### Example: which notes are lost

- **GIVEN** a note for tab 1 of window 5822 and one for window 4711
- **WHEN** the close of tab 2 of window 5822 answers that the tabs changed and the tab is still there
- **THEN** the note for window 5822 has no position any more, and the one for window 4711 stays
