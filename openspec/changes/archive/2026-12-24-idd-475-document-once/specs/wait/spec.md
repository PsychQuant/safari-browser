## MODIFIED Requirements

### Requirement: Wait for URL pattern

The system SHALL poll the URL of the target tab every 500 ms until it matches the given pattern, then exit. The `--for-url` flag accepts the pattern. (The previous `--url` flag was repurposed as a global targeting flag in #23 — see the `document-targeting` capability.)

The target SHALL be resolved once, before the first poll. Resolution time counts against `--timeout`, and the first poll SHALL always run, even when resolution used up the timeout. `--timeout` bounds when a poll after the first may start, and after an unsatisfied poll the wait SHALL ask to sleep no longer than until the deadline. It does not bound how long the command takes: resolving the target and a poll that has started are not cut short by `--timeout`, so the command can end later than it. The calls a poll makes, their own limits and what happens when one fails are not changed by this requirement and are not stated here. The command's help SHALL say that the command can end later than `--timeout`. Which tab is read is decided by the target form, a closed list:

1. The default target, `--window N` and `--window-id W` SHALL read the window's current tab at command start. Each poll SHALL check, in the same AppleScript as the read, that this tab is still the window's current tab, and SHALL otherwise fail with the target-tab-changed error. When the window's current tab cannot be read at command start (a timeout under load, a window with no tab), the target stays unanchored and every poll resolves it afresh, without that check; with `--window-id W` the command SHALL instead fail with a document-not-found error.
2. A URL-pattern target (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) SHALL be followed through its window's URL list. The first poll SHALL compare that list with the one read while resolving; every later poll with the previous poll's. While the tabs to its left are unchanged and its position still shows the URL it showed before, the tab is read in place. When that URL is shown by exactly one tab, and by exactly one tab before, the tab has moved there and SHALL be read at the new position. When its position shows another URL, the tabs to its left and the tab count are unchanged, the tabs to its right did not all move one place left, and the URL it showed is either shown by no tab now or was shown by several tabs before, it navigated: its new URL is read and becomes the URL to follow. Anything else SHALL fail with the target-tab-changed error; in particular a URL that was shown by one tab and is now shown by several tabs is ambiguous and is not followed, and so is a tab that navigates to the URL its right neighbour shows (the observation is the same as the tab closing and a tab opening at the end).
3. `--document N`, `--window N --tab-in-window M` and `--window-id W --tab-in-window M` SHALL read the tab at that position in its window, and SHALL fail with the target-tab-changed error only when that position no longer exists. With `--window-id W --tab-in-window M`, a window or tab that does not exist at command start SHALL fail with a document-not-found error.

When Safari gives no id for the window of the target, a target with `--profile`, a URL flag, `--document N` or `--tab-in-window M` SHALL fail before the first poll, with an error that names the target and the way that needs no id, `--window N` alone: a window number says neither which tab was meant nor whose window it is once the order of the windows changes. A target within a profile and `--document N` SHALL be looked up once, so that this is seen also when another window has an id or the order of the windows changes meanwhile. The default target and `--window N` SHALL be read as the current tab of the window that has that number at each poll, without a check that it is still the same window or tab; the error SHALL say so.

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

---
### Requirement: Wait for JS condition

The system SHALL poll a JavaScript expression every 500 ms until it evaluates to a truthy value, then exit. The target SHALL be resolved once, before the first poll, and anchored as `js` anchors it: the default target and `--window N` are checked on every poll to still be the window's current tab (while the window's current tab could be read at command start, as the wait for a URL pattern states), a URL-pattern target is followed as the following paragraph says, and `--document N` and `--window N --tab-in-window M` name a position and are not identity-checked. A tab that has vanished SHALL fail with the target-tab-changed error, and SHALL NOT list the tabs of other profiles. Resolution time counts against `--timeout`, and the first poll SHALL always run, even when resolution used up the timeout. `--timeout` bounds when a poll after the first may start, and after an unsatisfied poll the wait SHALL ask to sleep no longer than until the deadline. It does not bound how long the command takes: resolving the target and a poll that has started are not cut short by `--timeout`, so the command can end later than it. The command's help SHALL say that the command can end later than `--timeout`. Each poll SHALL probe for a blocking dialog on the window it reads, as `js` does. `--timeout 0` or a negative value SHALL poll once.

A URL-pattern target SHALL be followed through its window's URL list by the rules that the wait for a URL pattern follows it by (form 2 there), and the wait SHALL fail with the target-tab-changed error when they lose it or when the URL it shows no longer matches the pattern, whether or not another tab matches, with and without `--first-match`. An answer SHALL count only when the tab showed, just before the condition ran, the URL that was read for it; that URL SHALL be read in the same AppleScript, which SHALL also check the pattern before the condition runs (for `--url-regex` it is checked just before the script, since AppleScript has no regular expressions). Otherwise the tab is followed once more in the same poll, and when its URL has changed again the poll says nothing and the next one goes on. The URL of the page SHALL NOT be part of the script, nor of an error about its time limit, except as far as the user gave it. The windows are listed once for the whole wait, also when the tab moves; only a place that is gone between the two reads costs one more listing. What the rules cannot tell apart is not detected here either: a tab that closes while another one that matches opens in its place, a tab with the same URL that slides into its place, a tab that is moved to the right in the same half second in which it navigates, or a tab that is moved while another tab of the window shows the same URL. What the wait for a URL pattern says about a window without an id holds here as well.

A comment at the end of the condition SHALL NOT break it. An empty condition, or one of white space only, SHALL be refused before anything is read. When no poll got an answer from the page, as with a condition that does not parse, the timeout error SHALL say that the condition may not have run and has to be one expression, before it says anything about a hidden page.

#### Scenario: JS condition becomes true

- **WHEN** user runs `safari-browser wait --js "document.querySelector('.loaded')"` and the element eventually appears
- **THEN** the CLI exits with zero status once the expression is truthy

#### Scenario: JS condition timeout

- **WHEN** user runs `safari-browser wait --js "false" --timeout 3000`
- **THEN** the CLI exits with non-zero status with a timeout error about 3 seconds after it started (later when a resolution or a poll is still running at the deadline)

#### Scenario: a JS poll outlasts the timeout

- **WHEN** a `--js` poll is still running when `--timeout` elapses, whether it is the first poll or one that started before the deadline, and its answer is truthy
- **THEN** it SHALL NOT be interrupted or cancelled by `--timeout` and the wait SHALL exit with zero status; no further poll SHALL start after the deadline

#### Scenario: a JS resolution outlasts the timeout

- **WHEN** resolving the target takes longer than `--timeout` and the condition already holds
- **THEN** the wait SHALL poll once and exit with zero status

#### Scenario: a daemon request of a `--js` poll is not answered

- **WHEN** the call that evaluates the expression in a `--js` poll is a daemon request that was sent and not answered
- **THEN** the wait SHALL end with the error of that limit, unchanged, and SHALL NOT continue polling or report the timeout of `--timeout`

#### Scenario: a zero or negative timeout

- **WHEN** user runs `safari-browser wait --js "false" --timeout 0`
- **THEN** the wait SHALL poll once and exit with a timeout error

#### Scenario: the target is resolved once

- **WHEN** user runs `safari-browser wait --js "window.ready" --url "plaud" --timeout 1200` and the wait polls three times
- **THEN** the window and tab enumeration SHALL run once, not once per poll

#### Scenario: a position-named tab vanishes

- **WHEN** user runs `safari-browser wait --js "window.ready" --document 5` and that tab closes during the wait
- **THEN** the wait SHALL fail with the target-tab-changed error naming document 5

#### Scenario: the wait stays with the tab that was resolved

- **WHEN** user runs `safari-browser wait --js "window.ready" --url "plaud" --first-match` and the tabs of the window change while it runs
- **THEN** the wait does not end well for another tab that the rules can tell from its own

##### Example: the tab leaves the pattern

- **GIVEN** a window that shows `plaud/a` and `plaud/b`, and a condition that holds in `plaud/b` only
- **WHEN** the first tab goes to a login page after the first poll
- **THEN** the wait fails with the target-tab-changed error, and the condition ran in `plaud/a` only
- **AND** so it does when no other tab matches

##### Example: a tab before it closes

- **GIVEN** a window that shows `z`, `plaud/a` and `plaud/b`, and a condition that holds in `plaud/b` only
- **WHEN** the tab with `z` closes after the first poll
- **THEN** every later poll runs in `plaud/a`, the wait times out, and the windows were listed once

##### Example: a change between the two reads

- **GIVEN** the same window
- **WHEN** the tab with `z` closes after a poll read the URLs and before the condition runs
- **THEN** the answer of `plaud/b` does not count, and the wait goes on in `plaud/a`
- **AND** when the watched tab goes to a login page instead, the condition does not run there, and the wait fails with the target-tab-changed error

##### Example: a regular expression

- **GIVEN** the same window and `--url-regex "plaud/[ab]"`
- **WHEN** the tab with `z` closes after a poll read the URLs and before the condition runs
- **THEN** the answer of `plaud/b` does not count
- **AND** when the watched tab goes to a login page instead, the condition does not run there, and the wait fails with the target-tab-changed error

##### Example: an address that keeps changing

- **GIVEN** a watched tab whose URL changes between any two reads and always matches the pattern
- **WHEN** it stands still and the condition holds
- **THEN** the wait ends well

##### Example: the address is not sent along

- **GIVEN** a page at `https://plaud.example/cb?code=SECRET` that does not answer
- **WHEN** a poll reaches the time limit of its script
- **THEN** the error does not contain `SECRET`

##### Example: the tab closes

- **GIVEN** the watched tab closed, or its window, and two tabs of another profile match the pattern by then
- **WHEN** the next poll runs
- **THEN** the wait fails with the target-tab-changed error, which shows no address of those tabs

#### Scenario: a condition that cannot run

- **WHEN** user runs `safari-browser wait --js` with a condition that Safari cannot run
- **THEN** the wait says so, at once when it can tell and otherwise at its timeout

##### Example: the condition does not parse

- **GIVEN** the condition `window.ready;`
- **WHEN** the wait times out
- **THEN** the error says that the condition was never answered, may not have run, and has to be one expression

##### Example: the condition is empty

- **WHEN** user runs `safari-browser wait --js ""` or `safari-browser wait --for-url ""`
- **THEN** it fails as a usage error that names the flag

##### Example: a comment at the end

- **GIVEN** a page where `window.ready` is true
- **WHEN** the condition is `window.ready // done`
- **THEN** it holds
