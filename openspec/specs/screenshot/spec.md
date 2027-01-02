# screenshot Specification

## Purpose

TBD - created by archiving change 'phase2-advanced-features'. Update Purpose after archive.

## Requirements

### Requirement: Take window screenshot

The system SHALL capture the Safari front window using `screencapture -l <windowID>` and save it to the specified path (default: `screenshot.png`). Without a targeting flag and without Accessibility the window is found by the name of Safari's front window; when no name of a window can be read, which is commonly the missing Screen Recording permission, the first Safari window that is higher than 100 points is taken, and a warning on stderr SHALL say so and name `--window N`. When there is none, the command SHALL fail.

No executable check: which window is taken is decided from the list of windows of the machine that runs the tests.

#### Scenario: Screenshot with default path

- **WHEN** user runs `safari-browser screenshot`
- **THEN** a PNG file is saved to `screenshot.png` in the current directory

#### Scenario: Screenshot with custom path

- **WHEN** user runs `safari-browser screenshot /tmp/page.png`
- **THEN** a PNG file is saved to `/tmp/page.png`

---
### Requirement: Take full page screenshot

The system SHALL capture the full scrollable page content when `--full` flag is provided. This is achieved by using JavaScript to get the full page dimensions, resizing the window temporarily, capturing, then restoring.

Before the resize the page SHALL be brought to its top, and the command SHALL wait 300 ms for what the scroll sets off. It SHALL leave out the scroll and these 300 ms only when the page was at `scrollX` 0 and `scrollY` 0 when its size was read and all of this holds in the page at the time of the scroll, a closed list:

1. `scrollX` and `scrollY` are 0.
2. `document.readyState` is `complete`.
3. `document.fonts.status` is `loaded`.
4. `document.getAnimations()` is empty.
5. Each of `document.images` is `complete`.

When one of them cannot be read, it does not hold. The window SHALL be resized and restored also when the 300 ms are left out, with the 500 ms after the resize.

The list does not show what a script still does, for example content that is fetched after the load or an animation made with `requestAnimationFrame`. To capture such a page at a certain moment, `wait` is run first.

#### Scenario: Full page screenshot

- **WHEN** user runs `safari-browser screenshot --full /tmp/full.png`
- **THEN** a PNG capturing the entire scrollable page is saved to `/tmp/full.png`

#### Scenario: The wait after the scroll to the top

- **WHEN** `screenshot --full` brings the page to its top
- **THEN** it waits 300 ms before it resizes the window, unless the page was settled there already

##### Example: a settled page at the top

- **GIVEN** a page at 0, 0 that is complete, with its fonts loaded, one complete image and no animation
- **WHEN** the page is brought to its top
- **THEN** it is not scrolled

##### Example: any other page

- **GIVEN** that page with one change: `scrollX` 4, `scrollY` 4, `readyState` `interactive`, fonts that are loading, no `document.fonts`, a second image that is not complete, one animation, or no `document.getAnimations`
- **WHEN** the page is brought to its top
- **THEN** it is scrolled, and the command waits

##### Example: where the page was before

| Position when the size was read | The page at the time of the scroll | 300 ms |
| ------------------------------- | ---------------------------------- | ------ |
| 0, 0 | settled at the top | left out |
| 0, 4 or 4, 0 | settled at the top | waited |
| could not be read | settled at the top | waited |
| 0, 0 | not settled, or no answer | waited |


<!-- @trace
source: fix-pr-719-review
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Sources/SafariBrowser/Utilities/ImageCropping.swift
  - Tests/SafariBrowserTests/CaptureReadinessTests.swift
-->

---
### Requirement: Screenshot command accepts full TargetOptions

The `screenshot` command SHALL accept every targeting flag of `TargetOptions`: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window` and `--window-id` (each with or without `--tab-in-window`), `--tab`, `--document`, and `--profile`, which alone names the profile's first window; each of them, `--profile` given alone included, counts as a target (document-targeting, "Window-level commands act on the window they resolved"). When targeting flags are supplied, the system SHALL resolve the target through the native path resolver, after `--window <n>` was resolved to the window's id at command start (document-targeting, "Window number resolved to its id at command start"). The command SHALL ask for the bounds and the name of the window in one AppleScript that names it `window id <id>` and answers them as a list, so that no character of the name separates the two; its answer shows that the window is still open (document-targeting, "Window-level commands act on the window they resolved"). When the window is no longer open the command SHALL fail with a document-not-found error and capture nothing. No AppleScript of the command SHALL raise a window or make a tab current. The page steps of `--full` and `--element` (the size read, the scroll and its restore, the element-bounds read) SHALL run in the document that resolution fixed, as document-targeting, "Window-level commands act on the window they resolved", requires: `document of window id <id>` for a window target, and for a tab target that tab of `window id <id>`, each step after the three checks that requirement asks of a step in a named tab: the tab is still there, it is still the window's current tab, and, when it was found by its URL, it passes the URL check of that requirement. They SHALL NOT resolve the flags a second time. When the window is no longer open at a page step, or the window has no tab at the position the target named, the step SHALL fail with the document-not-found error of the resolved target; a tab position that no longer holds the window's current tab, or whose URL no longer passes the check, gets the error that names the tab.

A target that names a tab SHALL be looked at once more right before the picture is taken, with the same checks, with `--full` and without it. When a check fails the command SHALL fail as a page step does, and SHALL capture nothing. For a target that names a window, and when the listing carried no id for the window, there is nothing to look at, and no such AppleScript is sent.

 A capture with a targeting flag needs Accessibility to find the window: without it the command SHALL fail with the Accessibility error, for every targeting flag (`--profile` given alone, `--url-exact`, `--url-endswith` and `--url-regex` included, which captured the front window without Accessibility before they counted as a target), and SHALL NOT capture the front window in the target's place. When the scroll position cannot be restored after a `--full` capture, the command SHALL say so on stderr; the capture that was written stays, and the command does not fail for it. The subsequent capture behavior depends on whether the system has Accessibility permission, per the Hidden window capture requirement below.

The `screenshot` command SHALL NOT reject `--url`, `--tab`, or `--document` at validation time. A target that resolves to a tab that is not its window's current tab SHALL be refused.

The steps that read or scroll the page (`--full`, `--element`) SHALL address the target of that one resolution, so `--first-match` applies to them and warns once. For a target that names a tab, each step SHALL run only while its three checks hold; for a target that names only a window, each step addresses the tab that is current in that window. A step before the capture, or the measurement of the element to crop to, whose checks fail SHALL fail the command; putting the scroll position back afterwards is best effort and does not. When the scroll position is not put back, the line on stderr SHALL speak of the capture only when a picture was taken. When the id of a window named by `--window` could not be read at the start, the steps run in the window that was found for the capture, by its number, and not in whichever window is at that position by then. When the listing carried no window id, the steps address the resolved position instead and the checks are not made.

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

#### Scenario: The id of a window could not be read at the start

- **WHEN** `screenshot --full --window 2` cannot read the id of window 2 at the start, and another window is raised after the window was found for the capture
- **THEN** the page steps run in the window that is captured

##### Example: the page steps follow the capture

- **GIVEN** the window at position 2 is found with number 5822 for the capture
- **WHEN** another window is raised before the size of the page is read
- **THEN** the size is read in `window id 5822`, and so is the scroll

#### Scenario: A listing without window ids

- **WHEN** the listing of the windows carries no id for the window that a flag names
- **THEN** the page steps address the position that was resolved

##### Example: the page steps go to the captured window

- **GIVEN** two windows whose ids could not be read, window 1 with `https://w1.example/1` and window 2 with `https://w2.example/1`
- **WHEN** `screenshot --full --url w2.example/1` runs
- **THEN** window 2 is captured, and the page steps go to window 2 by its position

---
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

---
### Requirement: Crop Safari chrome with --content-only flag

The `screenshot` command SHALL accept a `--content-only` flag. When this flag is supplied, after capturing the Safari window, the system SHALL crop the output PNG so that only the Safari web content area (AXWebArea) is retained, excluding URL bar, tab bar, toolbar, and any other window chrome. The cropped PNG SHALL be written to the same output path the user specified.

The system SHALL locate the web content area by reading the `kAXWebAreaRole` child element of the resolved `AXUIElement` Safari window, recursively searching up to depth 3 and selecting the first matching element. The system SHALL read that element's `kAXPositionAttribute` and `kAXSizeAttribute` to obtain a screen-coordinate `CGRect` for the web content area.

When the AXWebArea cannot be located within depth 3, the system SHALL throw a `webAreaNotFound` error with guidance pointing the user to re-run without `--content-only`.

#### Scenario: Screenshot with --content-only crops chrome

- **WHEN** Safari has a window showing `https://example.com/` with a visible URL bar, tab bar, and toolbar
- **AND** Accessibility permission is granted
- **AND** the user runs `safari-browser screenshot /tmp/page.png --content-only`
- **THEN** the system SHALL capture the window
- **AND** SHALL crop the output to the AXWebArea rectangle
- **AND** SHALL write the cropped PNG to `/tmp/page.png`
- **AND** the output PNG SHALL NOT contain URL bar, tab bar, or toolbar pixels

#### Scenario: AXWebArea cannot be located

- **WHEN** the user runs `safari-browser screenshot /tmp/out.png --content-only` on a Safari window where the AXWebArea role is not reachable within depth 3 (e.g., private window with restricted AX tree, PDF preview tab)
- **THEN** the system SHALL throw `webAreaNotFound`
- **AND** the error message SHALL suggest re-running the command without `--content-only`


<!-- @trace
source: screenshot-content-only
updated: 2026-04-18
code:
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/SafariBrowserTests/ImageCroppingTests.swift
  - Sources/SafariBrowser/Utilities/ImageCropping.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
-->

---
### Requirement: --content-only requires Accessibility permission

When the user supplies `--content-only` and `AXIsProcessTrusted()` returns false, the system SHALL reject the command with an `accessibilityRequired` error before capturing. The error message SHALL describe that Accessibility permission is required for `--content-only`, the path to grant it (System Settings → Privacy & Security → Accessibility), and the alternative of re-running without `--content-only` to receive a chrome-included screenshot.

The system SHALL NOT fall back to a JavaScript-based viewport measurement path when Accessibility is missing. The system SHALL NOT emit a best-effort cropped PNG when the web content bounds cannot be measured via Accessibility APIs.

#### Scenario: --content-only without Accessibility is rejected

- **WHEN** `AXIsProcessTrusted()` returns false
- **AND** the user runs `safari-browser screenshot /tmp/out.png --content-only`
- **THEN** the system SHALL exit with `accessibilityRequired` error
- **AND** the error message SHALL include the path to grant Accessibility permission
- **AND** the error message SHALL mention the `--content-only`-free alternative
- **AND** the system SHALL NOT write any file to `/tmp/out.png`

#### Scenario: --content-only without AX does not fall back to JS viewport

- **WHEN** `AXIsProcessTrusted()` returns false
- **AND** the user runs `safari-browser screenshot /tmp/out.png --content-only`
- **THEN** the system SHALL NOT execute JavaScript to read `window.innerWidth` or `window.innerHeight`
- **AND** the system SHALL NOT write a chrome-stripped PNG based on a heuristic assumption


<!-- @trace
source: screenshot-content-only
updated: 2026-04-18
code:
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/SafariBrowserTests/ImageCroppingTests.swift
  - Sources/SafariBrowser/Utilities/ImageCropping.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
-->

---
### Requirement: --content-only combines with --full via resize-then-remeasure

When the user supplies both `--full` and `--content-only`, the system SHALL execute the existing `--full` resize-capture-restore flow and, after capturing the resized window, re-read the AXWebArea bounds on the resized window before cropping. The crop rectangle SHALL be computed from the post-resize AXWebArea bounds, not the pre-resize bounds.

The system SHALL restore the original window bounds after capture and crop, regardless of whether the crop step succeeded.

#### Scenario: --full --content-only crops chrome from scrollable capture

- **WHEN** Safari has a window showing a long scrollable page
- **AND** Accessibility permission is granted
- **AND** the user runs `safari-browser screenshot /tmp/long.png --full --content-only`
- **THEN** the system SHALL resize the window to the scrollable dimensions
- **AND** SHALL capture the resized window
- **AND** SHALL re-read the AXWebArea bounds on the resized window
- **AND** SHALL crop the captured PNG using the post-resize AXWebArea rectangle
- **AND** SHALL restore the original window bounds
- **AND** the output PNG SHALL NOT contain URL bar, tab bar, or toolbar pixels
- **AND** the output PNG SHALL contain the full scrollable content

#### Scenario: Window bounds restored even if crop fails

- **WHEN** the user runs `safari-browser screenshot /tmp/long.png --full --content-only`
- **AND** the crop step throws an error after capture succeeds
- **THEN** the system SHALL still restore the original window bounds
- **AND** SHALL propagate the crop error as the final command error


<!-- @trace
source: screenshot-content-only
updated: 2026-04-18
code:
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/SafariBrowserTests/ImageCroppingTests.swift
  - Sources/SafariBrowser/Utilities/ImageCropping.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
-->

---
### Requirement: --content-only skips crop when viewport matches window

The system SHALL detect the case where the AXWebArea bounds match the window bounds and skip the crop operation, writing the captured PNG unchanged. The system SHALL define "match" as: the AXWebArea width equals the window width exactly, AND the absolute difference between the window height and the AXWebArea height is less than 4 points.

The system SHALL NOT use percentage-based similarity thresholds for this detection.

#### Scenario: Fullscreen Safari with --content-only writes uncropped PNG

- **WHEN** Safari is in fullscreen mode with no visible chrome
- **AND** the AXWebArea bounds equal the window bounds within the tolerance
- **AND** the user runs `safari-browser screenshot /tmp/full.png --content-only`
- **THEN** the system SHALL NOT invoke the cropping logic
- **AND** SHALL write the captured PNG to `/tmp/full.png` as-is

#### Scenario: Reader Mode with --content-only writes uncropped PNG

- **WHEN** Safari is showing a page in Reader Mode, which hides most chrome
- **AND** the AXWebArea height is within 4 points of the window height
- **AND** the AXWebArea width equals the window width
- **AND** the user runs `safari-browser screenshot /tmp/reader.png --content-only`
- **THEN** the system SHALL skip the crop step
- **AND** SHALL write the captured PNG to `/tmp/reader.png` as-is


<!-- @trace
source: screenshot-content-only
updated: 2026-04-18
code:
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/SafariBrowserTests/ImageCroppingTests.swift
  - Sources/SafariBrowser/Utilities/ImageCropping.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
-->

---
### Requirement: HiDPI scale computed dynamically from captured image

When cropping, the system SHALL compute the points-to-pixels scale factor dynamically as `CGImage.width / windowBounds.width` (using the width in pixels of the captured PNG divided by the window width in points). The system SHALL multiply the viewport rectangle (in points) by this scale factor to obtain the crop rectangle in image-space pixels.

The system SHALL NOT use `NSScreen.backingScaleFactor` or any other static scale source for this calculation.

The system SHALL round the resulting crop rectangle to integer pixel coordinates using `CGRect.integral` before passing it to `CGImage.cropping(to:)`.

#### Scenario: Retina display window is cropped correctly

- **WHEN** Safari is on a retina display with `backingScaleFactor` = 2.0
- **AND** the window bounds are 1200 × 900 points
- **AND** the captured PNG is 2400 × 1800 pixels
- **AND** the AXWebArea is at (0, 100) points with size 1200 × 800 points
- **AND** the user runs `safari-browser screenshot /tmp/out.png --content-only`
- **THEN** the system SHALL compute scale = 2400 / 1200 = 2.0
- **AND** SHALL crop the captured PNG to the pixel rectangle (0, 200, 2400, 1600)

#### Scenario: Non-integer display scaling is cropped correctly

- **WHEN** Safari is on a display with macOS Display Scaling 1.5×
- **AND** the window bounds are 1600 × 1000 points
- **AND** the captured PNG is 2400 × 1500 pixels
- **AND** the AXWebArea is at (0, 130) points with size 1600 × 870 points
- **AND** the user runs `safari-browser screenshot /tmp/out.png --content-only`
- **THEN** the system SHALL compute scale = 2400 / 1600 = 1.5
- **AND** SHALL compute the unrounded crop rectangle (0, 195, 2400, 1305)
- **AND** SHALL round the crop rectangle to integer pixels via `CGRect.integral`
- **AND** SHALL crop the captured PNG to the integral rectangle

<!-- @trace
source: screenshot-content-only
updated: 2026-04-18
code:
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/SafariBrowserTests/ImageCroppingTests.swift
  - Sources/SafariBrowser/Utilities/ImageCropping.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
-->

---
### Requirement: Crop to element bounding box with --element flag

The `screenshot` command SHALL accept an `--element <selector>` option. When this option is supplied, after capturing the Safari window the system SHALL crop the output PNG to the bounding rectangle of the matched DOM element, excluding everything else in the window (Safari chrome and other page content).

The system SHALL resolve the element via `document.querySelectorAll(selector)` on the resolved target document (light DOM only; Shadow DOM is out of scope). The element's bounding rectangle SHALL be read via `getBoundingClientRect()`, which returns viewport-relative points. The system SHALL translate the viewport-relative rectangle to a window-relative rectangle by adding the AXWebArea origin (obtained via `getAXWebAreaBounds`) to the element's viewport-space origin, then pass the result to the existing `cropPNG` helper.

The `--element` option SHALL require Accessibility permission (for `getAXWebAreaBounds`). When `AXIsProcessTrusted()` returns false, the system SHALL throw `accessibilityRequired(flag: "--element")` before capturing.

#### Scenario: Screenshot with --element crops to element rectangle

- **WHEN** Safari has a window showing a page with `<div id="target">` at viewport coordinates (50, 100) with size 200×150 points
- **AND** Accessibility permission is granted
- **AND** the user runs `safari-browser screenshot /tmp/target.png --element "#target"`
- **THEN** the system SHALL capture the window
- **AND** SHALL translate the element's viewport rectangle to window-relative coordinates using the AXWebArea origin
- **AND** SHALL crop the output PNG to the element's window-relative rectangle
- **AND** the output PNG dimensions SHALL match the element's size (200×150 points) scaled by the HiDPI factor

#### Scenario: --element without Accessibility is rejected

- **WHEN** `AXIsProcessTrusted()` returns false
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element "#target"`
- **THEN** the system SHALL exit with `accessibilityRequired(flag: "--element")` error
- **AND** the error's errorDescription SHALL include an alternative that needs no permission: re-run without `--element` and without a flag that names a window or a tab, and crop externally
- **AND** the system SHALL NOT write any file to `/tmp/out.png`

##### Example: with and without a target

- **GIVEN** no Accessibility permission
- **WHEN** `screenshot --element h1` runs, and `screenshot --element h1 --url w2.example/1`
- **THEN** both fail with `accessibilityRequired(flag: "--element")` before anything is sent to Safari

<!-- @trace
source: screenshot-element-crop
updated: 2026-04-19
code:
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Tests/SafariBrowserTests/ElementCropTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/Fixtures/element-crop-test.html
-->

---
### Requirement: --element fails closed on no match, multi-match, zero-size, outside-viewport, and invalid selector

The system SHALL define six distinct fail-closed error paths for `--element`, each throwing a specific error case with a recovery hint:

1. When `querySelectorAll(selector).length == 0`, the system SHALL throw `elementNotFound(selector:)`.
2. When length > 1 AND `--element-index` is not supplied, the system SHALL throw `elementAmbiguous(selector:, matches:)` where `matches` contains, for each match in document order, the bounding rectangle, a compact attribute string (`tag.class#id`), and a text snippet (first 60 characters, whitespace-trimmed, or nil if no text content).
3. When `--element-index N` is supplied but N exceeds the match count OR N < 1, the system SHALL throw `elementIndexOutOfRange(selector:, index:, matchCount:)`.
4. When the selected element's `getBoundingClientRect()` returns width ≤ 0 OR height ≤ 0, the system SHALL throw `elementZeroSize(selector:)`.
5. When the selected element's rectangle extends beyond `window.innerWidth` or `window.innerHeight` (partially or fully outside the viewport), the system SHALL throw `elementOutsideViewport(selector:, rect:, viewport:)`. The system SHALL NOT automatically scroll the element into view.
6. When `querySelectorAll` raises a `SyntaxError` due to an invalid CSS selector, the system SHALL throw `elementSelectorInvalid(selector:, reason:)` where `reason` contains the JavaScript error message.

For each error path the system SHALL NOT write any file to the output path.

The `js` command that the errors `elementZeroSize` and `elementOutsideViewport` suggest SHALL have its code as one word in single quotes, so that it means the same when it is copied into sh, bash or zsh, whatever the selector holds. A line break in the selector is written as an escape of JavaScript. Code with another control character in it, such as an escape character, SHALL be left out for the word `CODE`. Each of the two errors SHALL say that the command needs the flags that named the tab, and that it looks at the first match.

#### Scenario: --element with no match fails closed

- **WHEN** the user runs `safari-browser screenshot /tmp/out.png --element "#does-not-exist"`
- **AND** the selector matches no elements on the page
- **THEN** the system SHALL throw `elementNotFound(selector: "#does-not-exist")`
- **AND** SHALL NOT write any file to `/tmp/out.png`

#### Scenario: --element with multi-match and no index fails closed with rich error

- **WHEN** the user runs `safari-browser screenshot /tmp/out.png --element ".card"`
- **AND** the page contains 3 elements matching `.card`
- **THEN** the system SHALL throw `elementAmbiguous(selector: ".card", matches: [...])`
- **AND** the error's `matches` array SHALL contain 3 entries in document order
- **AND** each entry SHALL include the element's bounding rectangle, a `tag.class#id` attribute string, and a text snippet of up to 60 characters
- **AND** the errorDescription SHALL suggest both refining the selector and using `--element-index N`

#### Scenario: --element-index out of range fails closed

- **WHEN** the page contains 2 elements matching `.card`
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element ".card" --element-index 3`
- **THEN** the system SHALL throw `elementIndexOutOfRange(selector: ".card", index: 3, matchCount: 2)`
- **AND** SHALL NOT write any file

#### Scenario: --element on hidden element fails closed

- **WHEN** the page contains `<div id="hidden" style="display:none;">`
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element "#hidden"`
- **THEN** `getBoundingClientRect()` SHALL return width 0 and height 0
- **AND** the system SHALL throw `elementZeroSize(selector: "#hidden")`
- **AND** SHALL NOT write any file

#### Scenario: --element on element outside viewport fails closed

- **WHEN** the page contains an element positioned at (0, 5000) and the viewport height is 1080
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element "#below-fold"`
- **THEN** the system SHALL throw `elementOutsideViewport(selector: "#below-fold", rect:, viewport:)`
- **AND** the system SHALL NOT scroll the page
- **AND** SHALL NOT write any file

#### Scenario: --element with invalid selector fails closed

- **WHEN** the user runs `safari-browser screenshot /tmp/out.png --element "div[unclosed-attr"`
- **AND** `querySelectorAll` raises a `SyntaxError`
- **THEN** the system SHALL throw `elementSelectorInvalid(selector:, reason:)` with `reason` containing the JavaScript error message
- **AND** SHALL NOT write any file

#### Scenario: A command that an error suggests

- **WHEN** the error of an element without a size, or outside of the viewport, suggests a `js` command
- **THEN** a shell that reads the line gets `js` and the code, and runs nothing of the selector

##### Example: a selector with quotes and a command in it

- **GIVEN** the selector `a[title="$(printf x)"]`, followed by a `'` and a backtick
- **WHEN** the line is given to `/bin/sh`
- **THEN** its words are `safari-browser`, `js` and the code with that selector; for a selector with an escape character the code is the word `CODE`


<!-- @trace
source: screenshot-element-crop
updated: 2026-04-19
code:
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Tests/SafariBrowserTests/ElementCropTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/Fixtures/element-crop-test.html
-->

---
### Requirement: --element-index disambiguates multi-match deterministically

The `screenshot` command SHALL accept an `--element-index <N>` option (1-indexed, positive integer). When both `--element` and `--element-index N` are supplied:

- If the selector matches at least N elements, the system SHALL select the Nth element in document order (the order returned by `querySelectorAll`) and proceed with the crop.
- If the match count is below N, the system SHALL throw `elementIndexOutOfRange` per the previous requirement.
- If the match count is exactly 1 AND N equals 1, the system SHALL accept this as a valid assertion (no error) and proceed.

The system SHALL reject `--element-index` when `--element` is not supplied, with a validation error at argument parsing time.

The system SHALL NOT support a silent first-match fallback. There is no `--first-match`-style flag for `--element` — the only disambiguation paths are refining the selector or supplying `--element-index`.

#### Scenario: --element-index picks the Nth match in document order

- **WHEN** the page contains 3 elements matching `.card` in document order at y=100, y=320, y=540
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element ".card" --element-index 2`
- **THEN** the system SHALL select the element at y=320 (the 2nd match)
- **AND** SHALL crop the output PNG to that element's bounding rectangle

#### Scenario: --element-index 1 on unique match is accepted

- **WHEN** the page contains exactly 1 element matching `#target`
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element "#target" --element-index 1`
- **THEN** the system SHALL accept the command
- **AND** SHALL crop the output PNG to the element's bounding rectangle

#### Scenario: --element-index without --element is rejected at validation

- **WHEN** the user runs `safari-browser screenshot /tmp/out.png --element-index 2`
- **AND** does NOT supply `--element`
- **THEN** the argument parser SHALL reject the command with a validation error
- **AND** SHALL NOT attempt a capture


<!-- @trace
source: screenshot-element-crop
updated: 2026-04-19
code:
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Tests/SafariBrowserTests/ElementCropTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/Fixtures/element-crop-test.html
-->

---
### Requirement: --element combines with --content-only and --full

The `--element` option SHALL combine legally with `--content-only` and `--full` in any pairing (including all three together). The system SHALL NOT reject these combinations at validation time.

Combination semantics:

- `--element` alone: measure element at current viewport, crop to element
- `--element --content-only`: semantically equivalent to `--element` alone because element coordinates are already viewport-relative (chrome-excluded); no validation error, no redundant operation penalty
- `--element --full`: resize the window to the scrollable page dimensions (existing `--full` flow), capture the resized window, measure the element rect **against the post-resize viewport**, then crop. The element rect SHALL be read AFTER resize, not before, because `getBoundingClientRect` coordinates change with viewport dimensions.
- `--element --full --content-only`: same as `--element --full`; chrome-stripping is implicit in the element crop math.

When `--element` is combined with `--full`, the system SHALL call `getElementBoundsInViewport` after the resize-settle phase, as part of the same post-resize measurement step that reads `getAXWebAreaBounds`. If the element lies outside the post-resize viewport (still possible for fixed-position elements at extreme offsets), the system SHALL throw `elementOutsideViewport` per the fail-closed requirement.

#### Scenario: --element --full crops to element when page fits within display

- **WHEN** the page's scrollable height is less than or equal to the display height
- **AND** contains an element `#target` at viewport coordinates (50, 100) with size 200×150
- **AND** the user runs `safari-browser screenshot /tmp/out.png --full --element "#target"`
- **THEN** the system SHALL resize the window to the scrollable page dimensions
- **AND** after resize the element's viewport rectangle SHALL fall within the post-resize viewport
- **AND** SHALL crop the output PNG to the element's rectangle
- **AND** SHALL restore the original window bounds

#### Scenario: --element --full fails closed when element remains outside display-clamped viewport

- **WHEN** the page is taller than the display (e.g., 6000pt page on an 1100pt-tall display)
- **AND** the target element is positioned below the display-clamped height (e.g., `#below-fold` at y=5000)
- **AND** the user runs `safari-browser screenshot /tmp/out.png --full --element "#below-fold"`
- **THEN** Safari SHALL clamp the requested resize height to the display height per macOS window-server rules
- **AND** the element SHALL remain outside the post-resize viewport
- **AND** the system SHALL throw `elementOutsideViewport(selector:, rect:, viewport:)`
- **AND** SHALL restore the original window bounds
- **AND** SHALL NOT write any file to the output path
- **AND** the error message SHALL suggest scroll-into-view as a workaround (automatic scroll is deferred to a follow-up change)

#### Scenario: --element --content-only produces same output as --element alone

- **WHEN** the page has `#target` at (50, 100) with size 200×150
- **AND** the user runs `safari-browser screenshot /tmp/a.png --element "#target"`
- **AND** ALSO runs `safari-browser screenshot /tmp/b.png --element "#target" --content-only`
- **THEN** both output PNGs SHALL have identical dimensions
- **AND** both SHALL contain only the element's pixel content


<!-- @trace
source: screenshot-element-crop
updated: 2026-04-19
code:
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Tests/SafariBrowserTests/ElementCropTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/Fixtures/element-crop-test.html
-->

---
### Requirement: accessibilityRequired errorDescription customizes alternative by flag

The `SafariBrowserError.accessibilityRequired(flag:)` error case's `errorDescription` SHALL produce a message whose alternative-recovery section adapts to the `flag` parameter:

- When `flag` is `"--content-only"`, the alternative SHALL suggest re-running without `--content-only` to receive a chrome-included screenshot that can be cropped externally.
- When `flag` is `"--element"`, the alternative SHALL suggest re-running without `--element` to capture the whole window, then cropping externally with tools like ImageMagick or `sips` to the element's bounding box.
- When `flag` is any other value, the alternative SHALL fall back to a generic "re-run without the flag" suggestion.

Every alternative SHALL say that without a flag that names a window or a tab the front window is captured, and SHALL NOT suggest such a flag: a named window needs the permission as well.

All message variants SHALL include the flag name verbatim, the System Settings path to grant Accessibility permission, and the rationale that JavaScript-based fallback was rejected during design for precision-sensitive operations.

#### Scenario: accessibilityRequired for --element suggests external crop

- **WHEN** an `accessibilityRequired(flag: "--element")` error is raised
- **THEN** the `errorDescription` SHALL contain the literal string `"--element"`
- **AND** SHALL contain the System Settings path to Privacy & Security → Accessibility
- **AND** SHALL suggest re-running without it to capture the whole window
- **AND** SHALL mention an external cropping tool (ImageMagick or `sips`)

#### Scenario: accessibilityRequired for --content-only suggests dropping the flag

- **WHEN** an `accessibilityRequired(flag: "--content-only")` error is raised
- **THEN** the `errorDescription` SHALL contain the literal string `"--content-only"`
- **AND** SHALL suggest re-running without `--content-only` as the alternative

##### Example: no alternative names a target

- **GIVEN** the errors for `--element`, `--content-only` and another flag
- **WHEN** their descriptions are read
- **THEN** each says what is captured without a targeting flag, and none contains `--window` or `--url`

<!-- @trace
source: screenshot-element-crop
updated: 2026-04-19
code:
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Tests/SafariBrowserTests/ElementCropTests.swift
  - Sources/SafariBrowser/Utilities/Errors.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Tests/Fixtures/element-crop-test.html
-->
