# wait Specification

## Purpose

TBD - created by archiving change 'phase1-core-cli'. Update Purpose after archive.

## Requirements

### Requirement: Wait for duration
The system SHALL pause execution for the specified non-negative number of milliseconds when no URL or JavaScript wait predicate is selected. The millisecond value SHALL be representable as UInt64 nanoseconds; otherwise the CLI SHALL return a validation error before sleeping, without an arithmetic trap. Predicate selection and precedence SHALL remain unchanged.

#### Scenario: Wait 2 seconds
- **WHEN** user runs `safari-browser wait 2000`
- **THEN** the CLI blocks for approximately 2000ms before exiting

#### Scenario: Conversion upper bound
- **WHEN** the pure conversion receives 18_446_744_073_709 milliseconds
- **THEN** it returns 18_446_744_073_709_000_000 nanoseconds without starting a wait

#### Scenario: Overflow rejected
- **WHEN** user runs `safari-browser wait 18446744073710`
- **THEN** the CLI returns a validation error naming the upper bound before starting a wait, rather than terminating by signal

#### Scenario: Negative duration
- **WHEN** the pure conversion receives -1 or Int.min
- **THEN** it returns the existing non-negative-value validation error before converting to UInt64

---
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

<!-- @trace
source: fix-pr-714-review
updated: 2027-01-02
code:
  - docs/roundtrip-benchmark.md
  - Tests/SafariBrowserTests/ResultSlotGetTests.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Tests/SafariBrowserTests/PageRoundTripTests.swift
-->

---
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

---
### Requirement: Default timeout

The system SHALL use a default timeout of 30000ms (30 seconds) for `--for-url` and `--js` wait operations when `--timeout` is not specified. The timeout has the meaning stated for the wait operations: it bounds when a poll after the first may start, not how long the command takes.

The timeout error of these wait operations SHALL state the timeout that was given: in seconds when it is a whole number of seconds (`Timeout after 30 seconds`), otherwise in milliseconds (`Timeout after 200 ms`). It SHALL NOT cut the timeout down to whole seconds.

#### Scenario: Default timeout applied

- **WHEN** user runs `safari-browser wait --for-url "never"` without `--timeout`
- **THEN** the CLI times out after 30 seconds (the requirement above says when it can end later)

#### Scenario: the timeout error states a timeout that is not whole seconds

- **WHEN** user runs `safari-browser wait --js "false" --timeout 200`, or `--timeout 1500`
- **THEN** the error is `Timeout after 200 ms`, or `Timeout after 1500 ms`, and not `Timeout after 0 seconds` or `Timeout after 1 seconds`

---
### Requirement: Wait for a randomized duration
The system SHALL support `safari-browser wait --jitter cauchy`, which draws one duration from a Cauchy distribution doubly truncated to [`--min`, `--max`] milliseconds and then pauses for that duration. Truncation SHALL discard mass outside the interval and renormalize; the system SHALL NOT clamp out-of-range draws to a bound. `--median` SHALL specify the median of the truncated distribution. Defaults SHALL be `--min 2000`, `--max 60000`, `--median 3000`; without `--scale`, the scale SHALL be 0.8 × min(`--median` − `--min`, `--max` − `--median`), which is 800 for the default bounds. `--max` above 3600000 ms SHALL be rejected unless `--allow-long-wait` is given. When the interquartile range of the truncated distribution is below 5% of `--median` or below one nanosecond, the system SHALL print a warning to stderr before waiting and SHALL still wait. `--scale` SHALL NOT exceed 100 × (`--max` − `--min`). `--seed <n>` SHALL fix the single duration drawn by that invocation, so that tests are reproducible within the same supported numerical environment; because each invocation is a separate process, repeating the same seed SHALL yield the same duration. `--max` SHALL be the only cap on a jittered wait; `--timeout` SHALL NOT apply. `--jitter` SHALL NOT be combined with positional milliseconds, `--for-url`, or `--js`.

#### Scenario: Default randomized wait stays within bounds
- **WHEN** user runs `safari-browser wait --jitter cauchy`
- **THEN** the CLI pauses for a duration strictly between 2000ms and 60000ms

#### Scenario: No point mass at the bounds
- **WHEN** 100000 durations are drawn with a fixed seed and default parameters
- **THEN** no drawn duration equals 2000ms or 60000ms, and the empirical median is within 1% of 3000ms

#### Scenario: Seed fixes the draw of one invocation
- **WHEN** user runs `safari-browser wait --jitter cauchy --seed 42` twice with the same parameters
- **THEN** both invocations request the same sleep duration within the same supported numerical environment
- **AND** the system SHALL guarantee reproducibility, not a one-to-one seed-to-duration mapping; collisions between different seeds are permitted

#### Scenario: Oversized scale is rejected
- **WHEN** user runs `safari-browser wait --jitter cauchy --scale 1e13`
- **THEN** the CLI returns a validation error stating the maximum scale for the interval, before starting a wait, and does not terminate by signal

#### Scenario: Unreachable median is rejected
- **WHEN** user runs `safari-browser wait --jitter cauchy --scale 5000 --median 3000`
- **THEN** the CLI returns a validation error that states the achievable median range for that scale, before starting a wait

#### Scenario: Conflicting wait modes are rejected
- **WHEN** user runs `safari-browser wait 2000 --jitter cauchy` or combines `--jitter` with `--for-url` or `--js`
- **THEN** the CLI returns a validation error before starting a wait

#### Scenario: Invalid parameters are rejected
- **WHEN** `--min` is negative, `--min` is not less than `--median`, `--median` is not less than `--max`, `--scale` is not positive, or `--max` exceeds the representable nanosecond range
- **THEN** the CLI returns a validation error before starting a wait

#### Scenario: Default scale follows the bounds
- **WHEN** user runs `safari-browser wait --jitter cauchy --min 1000 --max 3000 --median 1500` without `--scale`
- **THEN** the scale is 400 and the median is reachable, so the CLI waits instead of reporting an unreachable median

#### Scenario: Nearly fixed draws are reported
- **WHEN** user runs `safari-browser wait --jitter cauchy --min 1000 --max 3000 --median 1500 --scale 1`
- **THEN** the CLI prints a warning to stderr that the delays are nearly fixed, then waits

#### Scenario: A long upper bound needs an explicit opt-in
- **WHEN** user runs `safari-browser wait --jitter cauchy --max 600000000`
- **THEN** the CLI returns a validation error naming `--allow-long-wait`, before starting a wait
- **AND WHEN** the same command adds `--allow-long-wait`
- **THEN** the parameters are accepted

#### Scenario: Achievable median needs a location outside the truncation interval
- **WHEN** bounds are [0,10] ms, scale is 1 ms, and the requested median is 0.902 ms
- **THEN** the distribution SHALL be accepted and solved on the central monotone branch without restricting its untruncated location to [0,10]

#### Scenario: Sub-nanosecond or single-quantum interval
- **WHEN** the open interval between min and max contains fewer than two integer nanosecond durations
- **THEN** the CLI SHALL reject the request before sleeping rather than produce a fixed zero or single-quantum wait

##### Example: No integer nanosecond is available
- **GIVEN** min=1e-7 ms, max=9e-7 ms, median=5e-7 ms, scale=1e-7 ms
- **WHEN** the command is validated
- **THEN** it returns a validation error without sleeping

#### Scenario: Sleep API quantization
- **WHEN** a valid continuous duration is drawn
- **THEN** the CLI SHALL use the nearest representable integer nanosecond duration strictly inside the bounds represented by the parsed Double parameters, with checked conversion and no endpoint sleep
- **AND** it SHALL preserve the continuous truncated-Cauchy draw before this documented clock quantization

##### Example: Two legal ticks
- **GIVEN** min=1e-7 ms, max=2.9e-6 ms, median=1.5e-6 ms, scale=4e-7 ms
- **WHEN** the command passes a sampled duration to the sleep API
- **THEN** the argument is either 1 ns or 2 ns

#### Scenario: Numerical sampling failure
- **WHEN** bounded numerical resampling cannot produce a finite interior sample
- **THEN** the operation SHALL fail explicitly rather than substitute a fixed median

##### Example: Exhausted numerical resampling
- **GIVEN** an injected generator that always returns zero bits
- **WHEN** the sampler exhausts 64 attempts to obtain an interior uniform value
- **THEN** it throws numericalExhaustion and returns no duration

#### Scenario: Nanosecond quantization concentration is reported
- **WHEN** min=0 ms, max=3e-6 ms, median=1e-6 ms and scale=1e-7 ms
- **THEN** the CLI SHALL print a nearly fixed warning to stderr that names nanosecond resolution, even though the continuous IQR exceeds 5% of the median
- **AND** it SHALL still request a legal interior integer nanosecond sleep

---
### Requirement: Local fixed-duration waits

When a script runs step by step, `exec` MAY perform a plain delay itself, without a child process. A plain delay is a step whose `cmd` is `wait` and whose `args` have exactly one argument which, once its variables have their values, is made of the digits 0 to 9 only and is a duration that `wait` accepts, in a run without an exec-level target and without a timing trace. Every other `wait` step SHALL run as its own command.

#### Scenario: Local fixed-duration waits

- **WHEN** an untraced script waits a fixed number of milliseconds without a target
- **THEN** its output stays empty, and the checks around the step and its cancellation stay as they are

##### Example: what is a plain delay

| Arguments | Run | A plain delay |
| --------- | --- | ------------- |
| `250` | no target, no trace | yes |
| `0012` | no target, no trace | yes, 12 ms |
| `$ms`, which is `250` | no target, no trace | yes |
| `250` | with `--profile Work` | no |
| `250` | with a timing trace | no |
| `--`, `0` | no target, no trace | no |
| `12.5` | no target, no trace | no |
| `--for-url`, `x` | no target, no trace | no |

<!-- @trace
source: idd-654-fix1
updated: 2027-01-02
code:
  - CLAUDE.md
  - Tests/benchmark-performance-test.py
  - docs/performance.md
  - scripts/benchmark-performance.py
  - Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift
-->
