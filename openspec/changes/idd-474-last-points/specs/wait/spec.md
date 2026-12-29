## MODIFIED Requirements

### Requirement: Wait for JS condition

The system SHALL poll a JavaScript expression every 500 ms until it evaluates to a truthy value, then exit. The target SHALL be resolved once, before the first poll, and anchored as `js` anchors it: the default target and `--window N` are checked on every poll to still be the window's current tab (while the window's current tab could be read at command start, as the wait for a URL pattern states), a URL-pattern target is followed as the following paragraph says, and `--document N` and `--window N --tab-in-window M` name a position and are not identity-checked. A tab that has vanished SHALL fail with the target-tab-changed error, and SHALL NOT list the tabs of other profiles. Resolution time counts against `--timeout`, and the first poll SHALL always run, even when resolution used up the timeout. `--timeout` bounds when a poll after the first may start, and after an unsatisfied poll the wait SHALL ask to sleep no longer than until the deadline. It does not bound how long the command takes: resolving the target and a poll that has started are not cut short by `--timeout`, so the command can end later than it. The command's help SHALL say that the command can end later than `--timeout`. Each poll SHALL probe for a blocking dialog on the window it reads, as `js` does. `--timeout 0` or a negative value SHALL poll once.

A URL-pattern target SHALL be followed through its window's URL list by the rules that the wait for a URL pattern follows it by (form 2 there), and the wait SHALL fail with the target-tab-changed error when they lose it or when the URL it shows no longer matches the pattern, whether or not another tab matches, with and without `--first-match`. An answer SHALL count only when the tab showed, just before the condition ran, the URL that was read for it; that URL SHALL be read in the same AppleScript, which SHALL also check the pattern before the condition runs (for `--url-regex` it is checked just before the script, since AppleScript has no regular expressions). Otherwise the tab is followed once more in the same poll, and when its URL has changed again the poll says nothing and the next one goes on. The URL of the page SHALL NOT be part of the script, nor of an error about its time limit, except as far as the user gave it. The windows are listed once for the whole wait, also when the tab moves; only a place that is gone between the two reads costs one more listing. What the rules cannot tell apart is not detected here either: a tab that closes while another one opens in the same window, when the tab that is at its place then matches, a tab with the same URL that slides into its place, a tab that is moved to the right in the same half second in which it navigates, or a tab that is moved while another tab of the window shows the same URL. What the wait for a URL pattern says about a window without an id holds here as well.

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
