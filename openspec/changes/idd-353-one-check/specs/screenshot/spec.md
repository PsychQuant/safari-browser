## MODIFIED Requirements

### Requirement: Screenshot command accepts full TargetOptions

The `screenshot` command SHALL accept every targeting flag of `TargetOptions`: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window` and `--window-id` (each with or without `--tab-in-window`), `--tab`, `--document`, and `--profile`, which alone names the profile's first window; each of them, `--profile` given alone included, counts as a target (document-targeting, "Window-level commands act on the window they resolved"). When targeting flags are supplied, the system SHALL resolve the target through the native path resolver, after `--window <n>` was resolved to the window's id at command start (document-targeting, "Window number resolved to its id at command start"). The command SHALL ask for the bounds and the name of the window in one AppleScript that names it `window id <id>` and answers them as a list, so that no character of the name separates the two; its answer shows that the window is still open (document-targeting, "Window-level commands act on the window they resolved"). When the window is no longer open the command SHALL fail with a document-not-found error and capture nothing. No AppleScript of the command SHALL raise a window or make a tab current. The page steps of `--full` and `--element` (the size read, the scroll and its restore, the element-bounds read) SHALL run in the document that resolution fixed, as document-targeting, "Window-level commands act on the window they resolved", requires: `document of window id <id>` for a window target, and for a tab target that tab of `window id <id>`, each step after the three checks that requirement asks of a step in a named tab: the tab is still there, it is still the window's current tab, and, when it was found by its URL, it passes the URL check of that requirement. They SHALL NOT resolve the flags a second time. When the window is no longer open at a page step, or the window has no tab at the position the target named, the step SHALL fail with the document-not-found error of the resolved target; a tab position that no longer holds the window's current tab, or whose URL no longer passes the check, gets the error that names the tab.

A target that names a tab SHALL be looked at once more right before the picture is taken, with the same checks, with `--full` and without it. When a check fails the command SHALL fail as a page step does, and SHALL capture nothing. For a target that names a window, and when the listing carried no id for the window, there is nothing to look at, and no such AppleScript is sent.

 A capture with a targeting flag needs Accessibility to find the window: without it the command SHALL fail with the Accessibility error, for every targeting flag (`--profile` given alone, `--url-exact`, `--url-endswith` and `--url-regex` included, which captured the front window without Accessibility before they counted as a target), and SHALL NOT capture the front window in the target's place. When the scroll position cannot be restored after a `--full` capture, the command SHALL say so on stderr; the capture that was written stays, and the command does not fail for it. The subsequent capture behavior depends on whether the system has Accessibility permission, per the Hidden window capture requirement below.

The `screenshot` command SHALL NOT reject `--url`, `--tab`, or `--document` at validation time. A target that resolves to a tab that is not its window's current tab SHALL be refused.

The steps that read or scroll the page (`--full`, `--element`) SHALL address the target of that one resolution, so `--first-match` applies to them and warns once. For a target that names a tab, each step SHALL run only while its three checks hold; for a target that names only a window, each step addresses the tab that is current in that window. A step before the capture, or the measurement of the element to crop to, whose checks fail SHALL fail the command; putting the scroll position back afterwards is best effort and does not. When the scroll position is not put back, the line on stderr SHALL speak of the capture only when a picture was taken. When the listing carried no window id, the steps address the resolved position instead and the checks are not made.

The checks of a page step and the step are one AppleScript. The last look and the capture are not: the capture is of the window, whichever tab it shows at that moment, so a tab switch that lands between the two is not detected. Safari gives a tab no stable identity: a tab that took the position of a closed one is told apart by its URL only, and not at all when the target named the tab by its position.

#### Scenario: screenshot --url resolves target window

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/`
- **AND** user runs `safari-browser screenshot --url plaud /tmp/plaud.png`
- **THEN** the system SHALL resolve `--url plaud` to the plaud window index
- **AND** SHALL capture that window's content
- **AND** SHALL save the PNG to `/tmp/plaud.png`

#### Scenario: screenshot --document maps to owning window

- **WHEN** Safari has three documents across two windows
- **AND** user runs `safari-browser screenshot --document 3 /tmp/third.png`
- **THEN** the system SHALL identify which window owns the third document
- **AND** SHALL capture that window's content

#### Scenario: screenshot reads the window it resolved by its id

- **WHEN** user runs `safari-browser screenshot --window 2 /tmp/shot.png` and window 2 has id 5822 when the command starts
- **THEN** the bounds and the title are read from `window id 5822` in one AppleScript
- **AND** no AppleScript sent after the id was read names `window 2`

##### Example: geometry read by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | AppleScript that reads the bounds and the title |
| --- | --- |
| `screenshot --window 2 out.png` | names `window id 5822`; contains no `window 2`, no `set index`, no `activate`, no `set current tab`; answers a list of the bounds and the name, read in source form |
| `screenshot --url work.example/a1 out.png` | names `window id 5822` |
| `screenshot --url work.example/a2 out.png` | none is sent: the target is a background tab and the command refuses |
| `screenshot --window 2 out.png`, when window id 5822 closes after the id was read | none succeeds: document-not-found with the pattern `window 2 (window id 5822 at command start)` |

The capture itself is not covered by this Example: it needs Accessibility and a real Safari.

##### Example: the last look before the picture

The same windows. Tab 1 of window id 5822 was resolved.

| Flags | Before the picture | Result |
| --- | --- | --- |
| `--url work.example/a1` | nothing | captured |
| `--url work.example/a1` | tab 2 becomes current | the error that names `tab 1 of window id 5822`; nothing is captured |
| `--url work.example/a1` | tab 1 shows `https://other.example/` | the same error |
| `--url work.example --first-match` | tab 1 closes, and `https://work.example/a2` takes its position | the same error |
| `--window-id 5822 --tab-in-window 1` | tab 2 becomes current | the same error |
| `--window-id 5822` | tab 2 becomes current | captured; no AppleScript is sent for the look |

##### Example: page steps by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | What happens after the window was found | The page steps |
| --- | --- | --- |
| `screenshot --full --window 2 out.png` | window 3 is raised to the front, so window id 5822 is now window 3 | run in `document of window id 5822`; the windows are not enumerated; no step names a window by its position |
| `screenshot --full --url work.example/a1 out.png` | nothing | run in tab 1 of `window id 5822`, each after its three checks (there, current, URL check); the windows are not enumerated a second time |
| `screenshot --full --url work.example/a1 out.png` | tab 2 of window id 5822 becomes current, and window 3 now shows `https://work.example/a1` | fail with an error that names `tab 1 of window id 5822`; nothing runs in window 3 |
| `screenshot --full --window 2 out.png` | window id 5822 closes | fail with a document-not-found error whose pattern is `window 2 (window id 5822 at command start)` |
| `screenshot --full --window 1 --profile Work out.png` (windows 2 and 3 belong to `Work`) | window id 5822 closes | fail with a document-not-found error whose pattern is `window 1 (window id 5822 at command start)` and whose listing is the profile's remaining tab with its window id, `… (window id 6933): https://work.example/b1` |
| `screenshot --full --url work.example/a1 out.png` | window id 5822 closes | fail with a document-not-found error whose pattern begins `window id 5822 tab 1 (matched: `; not the error about the current tab |
| `screenshot --full --url work.example/b1 out.png` | window id 6933 has no tab any more | fail with a document-not-found error whose pattern begins `window id 6933 tab 1` |
| `screenshot --full --url work.example --first-match out.png` (three tabs match) | nothing | run in tab 1 of `window id 5822`, the tab the one resolution chose; the URL is not resolved a second time |
| `screenshot --full --url work.example --first-match out.png` | tab 1 of window id 5822 is closed; `https://work.example/a2`, which the flag also matches, takes position 1 and is current | fail with the error that names `tab 1 of window id 5822`: the URL at that position is not the URL the resolution read |
| `screenshot --full --url work.example/a1 out.png` | the page writes `#part` behind its own address | run in tab 1 of `window id 5822`: what is behind `#` may differ |
| `screenshot --full --url work.example/a1 --first-match out.png` | the page writes `#part` behind its own address | fail with the error that names `tab 1 of window id 5822` |
| `screenshot --full --url work.example/a1 out.png` | tab 1 of window id 5822 is closed; `https://work.example/a2` takes position 1 and is current | fail with the error that names `tab 1 of window id 5822`; nothing runs in the tab now at that position |
| `screenshot --full --window-id 5822 --tab-in-window 1 out.png` | both tabs but one of window id 5822 are closed, then the last one | fail with a document-not-found error whose pattern is `window id 5822 tab 1` |
| `screenshot --full --profile Work out.png` (windows 2 and 3 belong to `Work`) | nothing | run in `document of window id 5822`, the window that is captured |
| `screenshot --full --url-exact https://work.example/a1 out.png` | nothing | run in tab 1 of `window id 5822`, after the three checks |
| `screenshot --full --url work.example/a1 out.png`, when the scroll position cannot be restored after the capture | tab 2 became current after the capture | the command writes one line to stderr that the scroll position was not restored and that the capture may not show the page that was meant, and exits 0 |
| `screenshot --full out.png` | nothing | as before this requirement: the front window |
| `screenshot --full --window 2 out.png`, when the id of window 2 cannot be read | nothing | as before this requirement: `window 2` |

#### Scenario: Each targeting flag picks the window that is captured

- **WHEN** Safari's window 1 (id 101) shows `https://w1.example/1`, its window 2 (id 102) shows `https://w2.example/1`, each has two more tabs, and both belong to the profile `個人`
- **THEN** the window resolved for the capture is the one in the table

##### Example: flags and windows

| Flags | Window |
| ----- | ------ |
| `--url w2.example/1` | 2 |
| `--url-exact https://w2.example/1` | 2 |
| `--url-endswith w2.example/1` | 2 |
| `--url-regex w2\.example/1$` | 2 |
| `--window-id 102` | 2 |
| `--document 4` | 2 |
| `--profile 個人` | 1 |
| `--profile 其他` | none: document not found |
| `--url-exact https://w2.example/2` | none: a background tab is refused |
| (no flag) | none: no target is resolved |

#### Scenario: Page steps read the tab that was captured

- **WHEN** a URL pattern matches several tabs and `--first-match` is given
- **THEN** the page steps address the tab the capture was resolved to, without listing the tabs again

##### Example: ambiguous URL with --first-match

- **GIVEN** the pattern `w1.example` matches three tabs of window id 101, the first being its current tab
- **WHEN** the target of `screenshot --full --url w1.example --first-match` is resolved and a script is sent to it, as the page steps do
- **THEN** the script addresses tab 1 of window id 101, the tabs were listed once, and one warning was printed by both together

#### Scenario: A listing without window ids

- **WHEN** the listing of the windows carries no id for the window that a flag names
- **THEN** the page steps address the position that was resolved

##### Example: the page steps go to the captured window

- **GIVEN** two windows whose ids could not be read, window 1 with `https://w1.example/1` and window 2 with `https://w2.example/1`
- **WHEN** `screenshot --full --url w2.example/1` runs
- **THEN** window 2 is captured, and the page steps go to window 2 by its position

### Requirement: Hidden window capture via Accessibility bounds does not raise

When the system has Accessibility permission (`AXIsProcessTrusted()` returns true) and the user supplies a targeting flag that resolves to a window that is not currently frontmost, the screenshot command SHALL find that window among the Accessibility windows by its id: the id Safari gives a window is the window number that `_AXUIElementGetWindow` reads (compared on three windows of Safari on macOS 27, 2026-12-29). It SHALL capture the window by that number (`screencapture -x -l <number>`) WITHOUT raising it to the front. When no Accessibility window has that number the command SHALL fail with an error that says so, and SHALL NOT capture another window that has the same place, size or title. Only when Safari gave no id for the window SHALL it be found by its bounds, and by its name too when more than one window has those bounds. A capture by number shows the window itself, not what lies over it; `screencapture` includes windows that are attached to it, such as a sheet. Whether macOS gives the picture of a minimized window, or of a window on another Space, was not tried and is not promised.

When Accessibility permission is NOT granted, a screenshot with a targeting flag that finds its tab or window SHALL fail with `accessibilityNotGranted`, whose message names the targeting flags and says how to grant the permission, and SHALL capture nothing: without Accessibility the window cannot be told from another one. A target that is not found, is ambiguous or is a background tab fails with its own error first, except a `--window N` that does not exist, given without `--profile` and `--tab-in-window`: there the permission is looked at first. `--element` and `--content-only` need the permission with and without a targeting flag; without it they SHALL fail with `accessibilityRequired`, which names the flag, before a window is looked for. Any other screenshot without a targeting flag needs no Accessibility permission: it finds the front window by its Core Graphics name.

#### Scenario: Screenshot captures background window without raising

- **WHEN** Safari has two windows, window 1 (focused) showing `https://github.com/` and window 2 (background) showing `https://web.plaud.ai/`
- **AND** Accessibility permission is granted
- **AND** user runs `safari-browser screenshot --url plaud /tmp/plaud.png`
- **THEN** the system SHALL capture window 2's content into `/tmp/plaud.png`
- **AND** window 1 SHALL remain the frontmost window
- **AND** window 2 SHALL NOT be raised or brought to the active Space

##### Example: how the window is captured

- **GIVEN** a window that was found and has the window number 4242
- **WHEN** it is captured into `/tmp/plaud.png`
- **THEN** `screencapture` gets `-x -l 4242 /tmp/plaud.png`, and no rectangle

#### Scenario: A targeted screenshot without Accessibility fails

- **WHEN** Accessibility permission is NOT granted
- **AND** user runs `safari-browser screenshot --url plaud /tmp/plaud.png`
- **THEN** the command SHALL fail with `accessibilityNotGranted`, and the message SHALL say how to grant the permission
- **AND** no file SHALL be written

#### Scenario: The window that is captured has the id that was resolved

- **WHEN** the resolved window has the id 5822
- **THEN** the Accessibility window with the number 5822 SHALL be captured, wherever it is in the list

##### Example: which window of Accessibility is captured

The numbers of the Accessibility windows are, in order: not readable, 4711, 5822.

| Resolved id | Captured |
| --- | --- |
| 5822 | the third |
| 6933 | none: an error that names the id and says that no other window was captured |

#### Scenario: A window name cannot change which same-bounds window is captured

- **WHEN** Safari gives no id for the resolved window, two Safari windows have identical bounds, their Accessibility titles are `Bank` and `Bank` followed by U+001F and `evil`, and the target resolves to the second window
- **THEN** the system SHALL compare the second window's name as AppleScript reported it, cut at no character, with the Accessibility titles, and SHALL capture the second window
- **AND** the window's bounds and name SHALL be read as an AppleScript list in source form, so that no character in the name separates fields
- **AND** when the name equals no Accessibility title, or more than one, among the windows with those bounds, the system SHALL fail with `windowIdentityAmbiguous` and capture nothing
