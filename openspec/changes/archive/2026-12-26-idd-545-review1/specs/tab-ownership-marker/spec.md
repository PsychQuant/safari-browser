## MODIFIED Requirements

### Requirement: The click goes to the marked tab

With `--mark-tab` or `--mark-tab-persist`, `click` SHALL click in the tab that was marked, or nowhere (#545). The page SHALL be known by what the mark left in it, which is checked in the same step in the page as the click. The tab is looked for at the place where it was marked, and then among the tabs of the same window that the URL flag matches or, when none was given, that show the address it had when it was marked. With a URL flag its address SHALL still match, as without a marker. When it is not found, has left the pattern, or shows another page, also one with the same address, the command SHALL fail with the error of a target that changed, and nothing is clicked. A tab whose id or number could not be read before the mark is not looked for: when it has gone, the error is the one that the target has without a marker.

An answer of nothing SHALL NOT count as a click: a tab that is still loading runs no script. The search goes on after such a tab, and when the marked one is not found, the error SHALL say that a tab gave no answer and that it is not known whether the element was clicked. What the page throws, for a selector that is not valid for one, SHALL be the error of the command.

The target SHALL be looked up once for the mark and the click together, so the warning of `--first-match` is written once. Only when the tab leaves the pattern between the look and the mark is it looked up once more, as for any command, and the warning written again; the tab that is found then is the marked one. With `--mark-tab-persist` the click SHALL take away what the mark left in the page.

A step of `exec` that clicks resolves its target for itself.

#### Scenario: where the click goes

- **WHEN** `click` runs with `--mark-tab` or `--mark-tab-persist`, and the tabs change between the mark and the click
- **THEN** the marked tab is clicked once, or nothing is

##### Example: where the click goes

A window with the tabs `X` at `x.example`, `One` at `a.example/1`, the current one, and `Two` at `a.example/2`, and `click a` with `--url a.example --first-match`, with `--window-id 7 --tab-in-window 2`, with `--window-id 7`, or without a target:

| Between the mark and the click | The target | What is clicked |
| ------------------------------ | ---------- | --------------- |
| `X` closes | the URL or the number | `One` |
| `One` changes its address to `a.example/other` | the URL | `One` |
| `Two` becomes the current tab | `--window-id 7`, or none | `One` |
| `One` leaves the pattern | the URL | nothing, and the command fails |
| `One` closes | any with a window or a URL | nothing, and the command fails |
| `One` loads its page anew | the URL | nothing, and the command fails |

##### Example: a tab that gives no answer

- **GIVEN** the same tabs and targets
- **WHEN** `One` begins to load a page after the mark and runs no script yet
- **THEN** nothing is clicked, and the command fails with an error that says that a tab gave no answer
- **AND** when `X` closes instead, and `Two`, which comes to the place of `One`, is still loading, `One` is clicked

##### Example: a selector that is not valid

- **WHEN** `click` runs with the selector `a[`
- **THEN** the command fails with what the page said about it, and the title is put back

##### Example: the tab leaves the pattern before it is marked

- **GIVEN** `--url a.example --first-match`
- **WHEN** `One` leaves the pattern after the tabs were looked up and before the mark
- **THEN** `Two` is marked and clicked, and the title of `One` is untouched

##### Example: a profile, and windows without an id

- **GIVEN** a window of the profile `Home` in front of two windows of `Work`, and Safari gives none of them an id
- **WHEN** `click a --mark-tab --profile Work` runs
- **THEN** the window of `Work` that is in front of the other is marked and clicked, and no other window is sent anything

---
### Requirement: The marker stays with one tab

The title SHALL be read and marked in one step in the page, so that what is written comes from the page it is written to, and a title that has the marker already is left as it is. In ephemeral mode the page SHALL keep, under a name that no other command has, the title it had and the marked one; no title SHALL be sent to be compared or written, because `osascript` takes composed characters apart. The marker SHALL be taken off the tab it was put on, which is the one whose page has that name: neither its place, nor its address, nor an equal title tells it. It is looked for at the place where it was marked, whatever address that shows, and then among the tabs of the same window that show the address it had when it was marked or one that the URL flag matches, because it can have moved. A tab that no URL flag named is the one that was the current tab of its window, or had the given number, when it was marked, also when another one is the current tab afterwards, and also with `--profile` alone (#534). The title SHALL be written only when it is exactly the marked one, in the same step as that check, and the name SHALL be taken away in that step too. A page that does not answer SHALL NOT be asked again. No other tab SHALL get a title or a marker. A tab that moved to another window, or that moved and shows an address that is neither of these, is not found: it keeps the marker, and the line says so. The same holds when the id of the window, or the number of its current tab, could not be read before the mark, for a command without a target, for `--window <n>`, for `--window-id <id>` and for `--profile` alone, and another tab or window is in front afterwards: only the tab that is at that place then is asked.

#### Scenario: The tab leaves the pattern while it is marked

- **WHEN** `--mark-tab` or `--mark-tab-persist` is used with a URL flag, the tab leaves the pattern during the command, and another tab matches it
- **THEN** no title of another tab changes
- **AND** the outcome of the command is that of the operation, which does not happen when the tab leaves the pattern before it (Requirement: The click goes to the marked tab)

##### Example: no other tab gets the title

- **GIVEN** tabs with the titles `One` and `Two` that both match `a.example`, and `click a --url a.example --first-match --mark-tab`
- **WHEN** the first tab goes to another page after any of the steps
- **THEN** the second title is `Two`, and the command ends well when the click was before that

##### Example: the marker is taken off where it was put

| During the click | The titles afterwards |
| ---------------- | --------------------- |
| the address of the marked tab changes, its title does not | as before the command |
| a tab before it closes | as before the command |
| a tab before it closes, and another one that matches comes to its place | as before the command |
| a tab before it closes, and it shows another address that the pattern matches | as before the command |
| it goes to another page, and no other tab matches | that of the new page, and one line on stderr says that the title was not restored |

##### Example: it is told by what was left in it

- **GIVEN** a tab with the title `Dash`, and another tab of the window that matches as well and has the title `Dash` with a marker of its own
- **WHEN** the first is marked, and its address changes to one that does not match, but not its title
- **THEN** the first title is `Dash`, the second has its marker, and nothing is said
- **AND** a title that had a marker before the command has it afterwards, and no name is left in any page

##### Example: a title with accents

- **GIVEN** the titles `Café`, `データ` and `한글`, each character composed, and scripts that arrive with their characters taken apart
- **WHEN** `click a --url a.example --mark-tab` runs
- **THEN** each title is the same afterwards, code point by code point, and nothing is said

##### Example: a tab that is not named by its address

- **GIVEN** `click a --mark-tab` with `--window-id 7`, without a target, or with `--profile Work` alone while a window of another profile is in front, and a link that opens in another tab
- **WHEN** the new tab is the current one after the click
- **THEN** the marker is taken off the first tab, and the new one is not asked, nor is the window of the other profile

##### Example: a page that does not answer

- **GIVEN** a page that does not answer any more after the click
- **WHEN** the marker is to be taken off
- **THEN** it is asked once, no other tab is asked, and one line says that the title was not restored
