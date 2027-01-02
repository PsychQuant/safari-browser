## MODIFIED Requirements

### Requirement: Wait for URL pattern

The system SHALL poll the URL of the target tab until it matches the given pattern, then exit. The `--for-url` flag accepts the pattern. The wait SHALL sleep 500 ms between two polls, or the number of milliseconds of `--poll-ms`, a whole number from 100 to 500. `--poll-ms` SHALL be accepted only for a wait for a URL: with `--js`, a duration or `--jitter`, without `--for-url`, and with a number outside that range, it SHALL be refused before anything is read. (The previous `--url` flag was repurposed as a global targeting flag in #23 — see the `document-targeting` capability.)

The target SHALL be resolved once, before the first poll. Resolution time counts against `--timeout`, and the first poll SHALL always run, even when resolution used up the timeout. `--timeout` bounds when a poll after the first may start, and after an unsatisfied poll the wait SHALL ask to sleep no longer than until the deadline. It does not bound how long the command takes: resolving the target and a poll that has started are not cut short by `--timeout`, so the command can end later than it. The calls a poll makes, their own limits and what happens when one fails are not changed by this requirement and are not stated here. The command's help SHALL say that the command can end later than `--timeout`. Which tab is read is decided by the target form, a closed list:

1. The default target, `--window N` and `--window-id W` SHALL read the window's current tab at command start. Each poll SHALL check, in the same AppleScript as the read, that this tab is still the window's current tab, and SHALL otherwise fail with the target-tab-changed error. When the window's current tab cannot be read at command start (a timeout under load, a window with no tab), the target stays unanchored and every poll resolves it afresh, without that check; with `--window-id W` the command SHALL instead fail with a document-not-found error.
2. A URL-pattern target (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) SHALL be followed through its window's URL list. The first poll SHALL compare that list with the one read while resolving; every later poll with the previous poll's. While the tabs to its left are unchanged and its position still shows the URL it showed before, the tab is read in place. When that URL is shown by exactly one tab, and by exactly one tab before, the tab has moved there and SHALL be read at the new position. When its position shows another URL, the tabs to its left and the tab count are unchanged, the tabs to its right did not all move one place left, and the URL it showed is either shown by no tab now or was shown by several tabs before, it navigated: its new URL is read and becomes the URL to follow. Anything else SHALL fail with the target-tab-changed error; in particular a URL that was shown by one tab and is now shown by several tabs is ambiguous and is not followed, and so is a tab that navigates to the URL its right neighbour shows (the observation is the same as the tab closing and a tab opening at the end).
3. `--document N`, `--window N --tab-in-window M` and `--window-id W --tab-in-window M` SHALL read the tab at that position in its window, and SHALL fail with the target-tab-changed error only when that position no longer exists. With `--window-id W --tab-in-window M`, a window or tab that does not exist at command start SHALL fail with a document-not-found error.

When Safari gives no id for the window of the target, a target with `--profile`, a URL flag, `--document N` or `--tab-in-window M` SHALL fail before the first poll, with an error that names the target and the way that needs no id, `--window N` alone: a window number says neither which tab was meant nor whose window it is once the order of the windows changes. A target within a profile and `--document N` SHALL be looked up once, so that this is seen also when another window has an id or the order of the windows changes meanwhile. The default target and `--window N` SHALL be read as the current tab of the window that has that number at each poll, without a check that it is still the same window or tab; the error for a refused target SHALL say so. When no window has the number of `--window N` any more after a poll read one, the wait SHALL fail with the target-tab-changed error, and SHALL NOT list the tabs of other profiles.

An empty `--for-url`, or one of white space only, SHALL be refused before anything is read.

Every poll SHALL probe for a blocking dialog on the window it reads, as every other URL read does. Waiting with `--timeout 0` or a negative value SHALL poll once.

A poll that reads a window's tab URLs (forms 2 and 3) SHALL read them as one AppleScript list in source form, one entry per tab in tab order, with a tab that has no URL read as an empty entry. No character in a URL SHALL add an entry or move a later tab's URL to another position. An answer that is not a list of texts SHALL fail the wait with an error that names no URL.

#### Scenario: URL matches pattern

- **WHEN** user runs `safari-browser wait --for-url "dashboard"` and the current URL eventually contains "dashboard"
- **THEN** the CLI exits with zero status once the URL contains "dashboard"

#### Scenario: A URL holding U+001D does not move the tabs after it

- **WHEN** user runs `safari-browser wait --for-url "w1.example/53" --window 1 --tab-in-window 53`, tab 53 of that window shows `https://w1.example/53`, and the URL of tab 1 holds U+001D
- **THEN** the first poll reads tab 53's own URL and the CLI exits with zero status

#### Scenario: URL timeout

- **WHEN** user runs `safari-browser wait --for-url "never-match" --timeout 5000` and the URL never matches within 5 seconds
- **THEN** the CLI exits with non-zero status and stderr contains a timeout error

#### Scenario: The time between two polls

- **WHEN** user runs `safari-browser wait --for-url "/done"` with `--poll-ms`
- **THEN** the URL is polled at that interval, and every other rule of this requirement holds as without the option

##### Example: when a new address is seen

- **GIVEN** a tab that goes to `/done` 250 ms after the first poll, and reads that take no time
- **WHEN** the wait runs with the interval of the first column
- **THEN** it ends after the time and the number of polls in that row, and the target was resolved once

| `--poll-ms` | the wait ends after | polls |
| ----------- | ------------------- | ----- |
| `100` | 300 ms | 4 |
| `200` | 400 ms | 3 |
| not given | 500 ms | 2 |

##### Example: what is refused

- **WHEN** user runs `safari-browser wait` with `--for-url example --poll-ms` and `-1`, `0`, `1` or `501`, or with `--poll-ms 100` and `--js true`, `100`, or `--for-url example --js true`
- **THEN** the CLI exits with non-zero status and reads nothing

#### Scenario: Legacy `--url` syntax gets rename hint

- **WHEN** user runs `safari-browser wait --url "dashboard"` (pre-#23 syntax)
- **THEN** the CLI exits with non-zero status and the error message tells the user to use `--for-url` instead, explicitly mentioning that `--url` is now a targeting flag

#### Scenario: the target is resolved once

- **WHEN** user runs `safari-browser wait --for-url "/never" --url "plaud" --timeout 1200` and the wait polls three times
- **THEN** the window and tab enumeration SHALL run once, not once per poll

#### Scenario: the waited-for navigation happens in the target tab

- **WHEN** user runs `safari-browser wait --for-url "/done" --url "plaud"` and the tab named by `plaud` navigates to a URL containing `/done`
- **THEN** the wait SHALL exit with zero status, and SHALL NOT fail because the tab no longer matches `plaud`

#### Scenario: a tab to the left closes

- **WHEN** a `--url` target's tab is still on its page and a tab to its left closes, so its position changes
- **THEN** the wait SHALL keep reading that tab at its new position
- **AND** a tab that now sits at the old position SHALL NOT satisfy the wait

#### Scenario: a tab to the left closes while the target navigates

- **WHEN** a `--url` target's tab navigates in the same poll interval in which a tab to its left closes
- **THEN** the wait SHALL fail with the target-tab-changed error

#### Scenario: another tab becomes current

- **WHEN** the default target's window makes another tab current during the wait
- **THEN** the wait SHALL fail with the target-tab-changed error

#### Scenario: resolution outlasts the timeout

- **WHEN** resolving the target takes longer than `--timeout` and the condition already holds
- **THEN** the wait SHALL poll once and exit with zero status

#### Scenario: a poll outlasts the timeout

- **WHEN** a poll is still running when `--timeout` elapses, whether it is the first poll or one that started before the deadline
- **THEN** it SHALL NOT be interrupted or cancelled by `--timeout`, and its answer SHALL count: a condition that held in that poll ends the wait successfully
- **AND** no further poll SHALL start after the deadline, and the wait SHALL NOT ask to sleep past it

#### Scenario: the call that reads the URL reaches its own limit

- **WHEN** the call that reads the URL in a poll reaches its own time limit (a process timeout), or is a daemon request that was sent and not answered
- **THEN** the wait SHALL end with the error of that limit, unchanged, and SHALL NOT continue polling or report the timeout of `--timeout`

#### Scenario: a poll begins after the deadline was reached while sleeping

- **WHEN** polls are quick and the deadline falls while the wait sleeps between two polls
- **THEN** no poll SHALL start at or after the deadline

#### Scenario: a blocking dialog is reported on every poll

- **WHEN** a wait runs longer than the dialog probe's cache lifetime with the default target, `--window N`, or a `--url` target
- **THEN** the window SHALL be probed again after that lifetime, so a dialog that opens mid-wait is reported

#### Scenario: a window without an id

- **WHEN** Safari gives no id for the windows and user runs `wait` with a target
- **THEN** a target that names a tab or a profile is refused, and the current tab of a window is read

##### Example: a window of a profile

- **GIVEN** window 1 of another profile and windows 2 and 3 of profile P, none with an id
- **WHEN** user runs `safari-browser wait` with `--js` or `--for-url` and `--profile P`, alone or with `--window 1`, `--document 1` or `--window 1 --tab-in-window 1`
- **THEN** the wait fails, the error names `P` and `--window N`, and no page was read

##### Example: the other window has one

- **GIVEN** window 1 of another profile and window 2 of profile P without an id, window 3 of P with one, and a condition that holds in window 3
- **WHEN** user runs `safari-browser wait` with `--profile P` and `--window 1 --tab-in-window 1` or `--document 1`
- **THEN** the wait is refused, and window 3 is not read

##### Example: a tab named by its URL

- **GIVEN** a window without an id whose tabs show `https://plaud.example/a` and `https://plaud.example/b`
- **WHEN** user runs `safari-browser wait --js "window.ready" --url "plaud.example/a"`, or `--for-url "/b"`
- **THEN** the wait fails, the error names `plaud.example/a` and `--window N`, and no page was read

##### Example: a tab named by its place

- **GIVEN** a window without an id that has two tabs
- **WHEN** user runs `safari-browser wait` with `--window 1 --tab-in-window 1`, `--window 1 --tab-in-window 2`, `--document 1` or `--document 2`
- **THEN** the wait fails, the error names that window and tab or that document, and `--window N`, and no page was read

##### Example: the current tab

- **GIVEN** two windows without an id
- **WHEN** user runs `safari-browser wait` without a target or with `--window 2`, and the condition or address holds in the current tab of the first or the second window
- **THEN** the wait ends well

##### Example: the order of the windows changes

- **GIVEN** two windows without an id, and a condition or address that holds in the first one only
- **WHEN** user runs `safari-browser wait --window 2`, and the first window becomes the second one after the first poll
- **THEN** the wait ends well, for the window that has the number 2 by then

##### Example: a document while the order of the windows changes

- **GIVEN** a first window without an id and a second one with an id, two tabs each, and a condition or address that holds in the second tab of the second window
- **WHEN** user runs `safari-browser wait --document 2`, and the two windows change places after the windows were listed
- **THEN** the wait is refused, and no page was read

##### Example: the window closes

- **GIVEN** two windows without an id, and a condition or address that holds in neither
- **WHEN** user runs `safari-browser wait --window 2`, and the second window closes after the first poll
- **THEN** the wait fails with the target-tab-changed error, which names window 2 and no address of the other window
