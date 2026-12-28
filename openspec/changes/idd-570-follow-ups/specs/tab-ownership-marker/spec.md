## MODIFIED Requirements

### Requirement: Ephemeral marker default

When `--mark-tab` is opted in (without `--mark-tab-persist`), the system SHALL apply the marker to the target tab's title before the operation begins and SHALL remove the marker after the operation completes (success, failure, or partial failure). In both modes the target SHALL be settled on one tab before anything is written: the tab that the URL flag names, the tab with the given number, or the current tab of its window, by the id of that window and the number of the tab (#534, #555). With `--profile` that window is one of the profile. The current tab of a window SHALL be marked only while it is the current one, which is checked just before the mark; when it is not any more, or has gone, the command SHALL fail with an error that names the target it was given, and nothing is marked. What comes to the front after that changes nothing: neither for the mark, nor for the click, nor for the title that is put back, and the tabs of no other window are read for them. When Safari does not say that id, or which tab is the current one, nothing SHALL be marked: at the next step another tab could be at that position. That is so for a command without a target, for `--window <n>` whose id could not be read when the command started (document-targeting), and for every other target when the windows are listed without an id. `click` SHALL then fail with an error that says so, and nothing is clicked; the steps of `exec` run all the same, and one line says that the title was not marked. A target that is not there has the error that it has without a marker. The two flags SHALL be mutually exclusive: `--mark-tab` selects ephemeral mode (the default opt-in), `--mark-tab-persist` selects persist mode. In persist mode, the marker SHALL remain on the title after the invocation exits and SHALL be removed only by an explicit `safari-browser tab unmark` invocation or by Safari closing the tab.

#### Scenario: ephemeral mode wraps then restores

- **WHEN** `--mark-tab` is invoked (ephemeral implicit)
- **AND** the operation succeeds
- **THEN** the title SHALL be byte-identical before and after the invocation, unless the page changed it meanwhile (Requirement: Best-effort title-restore on race)

#### Scenario: ephemeral cleanup runs even on operation failure

- **WHEN** `--mark-tab` is invoked
- **AND** the operation throws (e.g., `elementNotFound`)
- **THEN** cleanup SHALL still run before the CLI exits. When it takes the marker off, and when it leaves the title and writes one line instead, is what Requirement: The marker stays with one tab and Requirement: Best-effort title-restore on race say, as after an operation that went well
- **AND** the original error SHALL still be surfaced to the caller

##### Example: the tab is gone before it is marked

- **GIVEN** `click a` with `--mark-tab` or `--mark-tab-persist` and without a target, and a front window whose tab goes away, or whose current tab becomes another one, once it was read which one it is
- **WHEN** the title is to be marked
- **THEN** the error names the current tab of the front window, no title is changed, nothing is clicked, and the tabs of other windows are not read

##### Example: another window comes to the front

- **GIVEN** `click a --mark-tab` without a target, and a window without a tab that comes to the front once it was read which tab is in front
- **WHEN** the command goes on
- **THEN** the tab that was in front is marked and clicked, and has its title back

#### Scenario: persist mode survives invocation boundary

- **WHEN** `safari-browser click button --url plaud --mark-tab persist` runs and exits 0
- **THEN** the tab title SHALL still contain the marker after exit
- **AND** a subsequent `safari-browser tab is-marked --url plaud` SHALL exit 0

#### Scenario: tab unmark removes a stuck marker

- **WHEN** a previous `--mark-tab-persist` invocation crashed before its restore step ran
- **AND** the user runs `safari-browser tab unmark --url plaud`
- **THEN** the marker SHALL be removed from the title
- **AND** the command SHALL exit 0

### Requirement: The click goes to the marked tab

With `--mark-tab` or `--mark-tab-persist`, `click` SHALL click in the tab that was marked, or nowhere (#545). The page SHALL be known by what the mark left in it, which is checked in the same step in the page as the click. The tab is looked for at the place where it was marked, and then among the tabs of the same window that the URL flag matches or, when none was given, that show the address it had when it was marked. With a URL flag its address SHALL still match, as without a marker. When it is not found, has left the pattern, or shows another page, also one with the same address, the command SHALL fail with an error which says that the marked tab was not found again and that no other tab was clicked. A click that closes its tab can be answered by Safari with "no such tab", which looks the same; so the error SHALL say too that the marked tab can have been clicked, when the click closed it or took it away (#570). A tab whose window Safari gives no id for, or that a list without ids names, is not marked (Requirement: Ephemeral marker default), and so not clicked.

An answer of nothing SHALL NOT count as a click: a tab that is still loading runs no script. When the tab gives no answer to the mark itself, nothing is marked, and the command SHALL fail with an error that says so. The search goes on after such a tab, and when the marked one is not found, the error SHALL say that a tab gave no answer and that it is not known whether the element was clicked. What the page throws, for a selector that is not valid for one, SHALL be the error of the command.

The target SHALL be looked up once for the mark and the click together, so the warning of `--first-match` is written once. Only when the tab leaves the pattern, or moves within its window, between the look and the mark is it looked up once more, as for any command, and the warning is written again when several still match; the tab that is found then is the marked one. With `--mark-tab-persist` a click that goes to the marked tab SHALL take away what the mark left in the page; when it goes nowhere, that stays until the page is left, or until a later call that makes a slot removes it (unused for ten minutes).

A step of `exec` that clicks resolves its target for itself.

#### Scenario: where the click goes

- **WHEN** `click` runs with `--mark-tab` or `--mark-tab-persist`, and the tabs change between the mark and the click
- **THEN** the marked tab is clicked once, or nothing is

##### Example: where the click goes

A window with the tabs `X` at `x.example`, `One` at `a.example/1`, the current one, and `Two` at `a.example/2`, and `click a` with `--url a.example --first-match`, with a number of the tab (`--window-id 7 --tab-in-window 2`, `--window 1 --tab-in-window 2` or `--document 2`), with `--window-id 7`, or without a target:

| Between the mark and the click | The target | What is clicked |
| ------------------------------ | ---------- | --------------- |
| `X` closes | the URL or the number | `One` |
| `One` changes its address to `a.example/other` | the URL | `One` |
| `Two` becomes the current tab | `--window-id 7`, or none | `One` |
| `One` leaves the pattern | the URL | nothing, and the command fails |
| `X` closes, and `One` changes its address to `a.example/other` | the number | nothing, and the command fails; `One` keeps the marker |
| `One` closes | any with a window or a URL | nothing, and the command fails |
| `One` closes, the only tab of the only window | `--window-id 7`, or none | nothing, and the command fails; no other window is read |
| `One` loads its page anew | the URL | nothing, and the command fails; the error says that the page may have been loaded anew |

##### Example: a tab that gives no answer

- **GIVEN** the same tabs and targets
- **WHEN** `One` begins to load a page after the mark and runs no script yet
- **THEN** nothing is clicked, and the command fails with an error that says that a tab gave no answer
- **AND** when `X` closes instead, and `Two`, which comes to the place of `One`, is still loading, `One` is clicked

##### Example: a tab that is still loading when it is to be marked

- **WHEN** `One` is still loading when `click` with a marker is to mark it
- **THEN** nothing is clicked, no title is changed, and the error says that the tab gave no answer when it was to be marked
- **AND** the steps of `exec` with a marker run all the same, since one of them can wait for the page, and one line says that the title was not marked

##### Example: a selector that is not valid

- **WHEN** `click` runs with the selector `a[`
- **THEN** the command fails with what the page said about it, and the title is put back
- **AND** with `--mark-tab-persist` the marker stays

##### Example: Safari answers the click with "no such tab"

- **GIVEN** a click that closes its tab, which Safari answers with the error -1728
- **WHEN** `click a` runs with `--mark-tab` or `--mark-tab-persist`
- **THEN** the tab was clicked once, no other tab is clicked, and the command fails; the error says that the marked tab can have been clicked itself

##### Example: the tab leaves the pattern before it is marked

- **GIVEN** `--url a.example --first-match`
- **WHEN** `One` leaves the pattern after the tabs were looked up and before the mark
- **THEN** `Two` is marked and clicked, and the title of `One` is untouched

##### Example: a window without an id

- **GIVEN** Safari does not say the id of the window
- **WHEN** `click a` runs with `--mark-tab` or `--mark-tab-persist`, without a target or with `--window 1`, `--profile Work`, `--url a.example` or `--document 2`
- **THEN** no title is changed, nothing is clicked, and the error says that Safari did not say which window or tab this is
- **AND** with `--url` and `--document` that is so also when Safari says an id once it is asked for the window by its position
- **AND** the steps of `exec` with a marker run all the same, and one line says that the title was not marked
