## MODIFIED Requirements

### Requirement: Window-level commands act on the window they resolved

`close`, `pdf`, `screenshot`, `upload` on its native path (`--native` or `--allow-hid`), and `open` when it reveals an existing tab SHALL, once their target is resolved, name the target window as `window id <id>` in every AppleScript they send afterwards, where `<id>` is the id the resolution read for that window. After the resolution no AppleScript of the command SHALL name the target window by its position (`window <n>`), and none SHALL reach the target window through Safari's `front window`, except inside a check that stops the command unless `id of front window` is `<id>`. An enumeration that lists every window does not name the target, and neither does the new tab `open` creates in the front window when it leaves a window on another Space alone. The steps a System Events block performs on the file sheet of the front window are outside this sentence; that check is what guards them (see file-upload).

Two cases keep the position, and the list is closed:

1. `close`, `pdf` or `screenshot` was given no targeting flag and no `--profile`. The command acts on the front window with the scripts it sent before this requirement (safari-browser#287).
2. No id is available for the window: `--window <n>` stayed a position at command start (the note of "Window number resolved to its id at command start" was written), or the enumeration record of the resolved window carries no window id. The command sends the same scripts, with the same checks, with `window <n>` in place of `window id <id>`, except for these three, a closed list: the native `upload` path fails and opens no file dialog, because its worker holds one window by its id (file-upload); `screenshot` makes the two reads it made before this requirement (an existence probe, then the bounds and the name), and its page steps run in the window that Accessibility found at that position, by its number, which is Safari's id, with the checks of a step in a named tab when the target names a tab; when the enumeration record carries no window id they name the position the resolution found, without those checks; `pdf`'s export script by position has no existence check of its own, so a window that is gone ends it with Safari's own error and not with a document-not-found error.

Every targeting flag counts as a target for each of these commands: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window`, `--window-id`, `--tab`, `--document`, and `--profile` given alone. A command given any of them SHALL resolve it before it acts or captures anything, and SHALL fail as the resolution fails (no match, several matches, a profile with no open window) without acting on, or capturing, Safari's front window in its place. `screenshot` did not count `--profile` alone, `--url-exact`, `--url-endswith` and `--url-regex` before (safari-browser#233): it captured the front window whatever they named.

A window id the user typed with `--window-id` is never a position: the command names `window id <id>` whatever the enumeration record of that window carries.

When the resolution names one tab (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab`, `--document`, `--tab-in-window`, or the URL `open` was asked to reveal), the command SHALL name it `tab <t> of window id <id>`. `<t>` is a position inside that window (safari-browser#188).

When the tab was found by its URL (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, or the URL `open` was asked to reveal), the first AppleScript that acts on it (closes it, makes it the current tab, or raises its window) SHALL check the tab's URL before it acts, in that same AppleScript, and SHALL act only when the check holds. The check is case-sensitive. For `--url`, `--url-exact` and `--url-endswith` it holds when the URL still satisfies the flag and is the URL the resolution read for that tab, apart from what is behind `#` in either of the two. With `--first-match`, for `--url-regex`, and when the window is named by its position, it holds when the whole URL equals the one that was read. A URL longer than 2,000 characters is compared by its first 2,000. The flag alone is not enough: a tab that was still loading when the flag was matched can satisfy it by the time that it takes the position of the tab that was found. What is behind `#` may differ because a page writes there while it is used; with `--first-match` several tabs satisfied the flag, and that part can be all that tells them apart. A regular expression is not evaluated in AppleScript, and at a position there can be a tab of another window. For `open` it holds when the URL equals the requested URL. When the check fails the command SHALL fail with a target-changed error and SHALL NOT resolve the target again. The error SHALL say what the command had done by then, one of two, a closed list: (1) before any action of the command, that nothing was done to the tab; (2) in the native `upload` path after its tab script, at the read that checks the target or at the first checks of its worker, that the tab script had already run, so the tab was made current if it was not, and that the file input was not clicked and no window was raised. A tab named by its position (`--tab`, `--document`, `--tab-in-window`) is not checked. `pdf` and the native `upload` paths run the check on every tab the resolution names, whether or not it was the current tab of its window when it was resolved.

A step that runs in a named tab of `window id <id>` after the resolution (the read of the native `upload` path, and the page steps of `screenshot`) SHALL make three checks in the same AppleScript as the step, in this order, and SHALL NOT act when one fails: (1) the window still has a tab at position `<t>`; when it has fewer tabs the step fails with the document-not-found error below, also when the window still has other tabs; (2) that tab is still the window's current tab; (3) when the tab was found by its URL, the URL check of the paragraph above holds, the same check as in the first AppleScript that acts. A step that fails check (2) or (3) is not sent to any other tab, and the target is not resolved again. The native `upload` paths then fail with the target-changed error above; a page step of `screenshot` fails with an error that names the tab and says that the tab now at that position is not the window's current tab or does not pass the URL check, and that a tab closed or moved to its left also changes the position. Check (3) is what tells the tab from a neighbour that took its position when the tab closed: by position and current-tab alone the two are the same. Two tabs whose URLs are the same, or are the same in their first 2,000 characters, cannot be told apart, nor, where the check leaves out what is behind `#`, two that differ only there and both satisfy the flag. A tab whose own URL changed since the resolution, by a redirect or by the page, fails the check like a neighbour, except for what is behind `#` where the check leaves that out. The position is all the command has for a tab (safari-browser#188): when a tab to the left of the named tab closes, the named tab is one position lower and the step does not run, with a document-not-found error when the named position no longer exists and the error that names the tab otherwise. A tab named by its position has no check (3). The worker of the native `upload` path makes the same three checks in its first Safari block (file-upload).

The page steps of `screenshot --full` and `screenshot --element` (the size read, the scroll and its restore, the element-bounds read) SHALL run in the document the resolution fixed: `document of window id <id>` when the target names a window, and `tab <t> of window id <id>` when it names a tab. They SHALL NOT resolve the command's flags a second time.

When the target window is no longer open at a step that names it by its id, the command SHALL fail with a document-not-found error before that step acts: no tab is closed, no tab is made current, no window is raised, no keystroke or click is sent, and nothing is captured. The command SHALL NOT act on the window now in that position, on the front window, or on any other window. For a window whose id was read from `--window <n>` at command start, the error's pattern SHALL be the one "Window number resolved to its id at command start" defines. The same holds when the window is open but has no tab at the position the resolution named: the command SHALL fail with a document-not-found error before any tab is made current, any window is raised, or any keystroke is sent.

Two kinds of step are outside the paragraph above: what `pdf` does after its script (pdf-export), and the owner checks of `upload`'s worker after its first Safari block (file-upload). One that fails ends the command with an error of its own, which names what went wrong. That error is not a document-not-found error.

A script reports that its window is gone, that a named tab is gone, or that a check failed, by ending with an AppleScript error number of its own: 9002, 9003 and 9001. The command SHALL recognise these by the number at the end of the error, never by the error's text: the scripts include System Events blocks, whose error text can carry a window's name, which is a page's title.

The Examples below check the AppleScript text each command sends and the order it is sent in. What a keystroke, a raise or a capture does on a real Safari is outside their reach.

#### Scenario: A window raised after the resolution does not redirect the command

- **WHEN** user runs `safari-browser close --window 2`, window 2 has id 5822 when the command starts, and another window is raised to position 2 before the tab is closed
- **THEN** the current tab of `window id 5822` is closed
- **AND** no AppleScript sent after the id was read names `window 2`

#### Scenario: The target window closes before the command acts

- **WHEN** user runs `safari-browser close --window 2`, window 2 has id 5822 when the command starts, and that window closes before the tab is closed
- **THEN** the command fails with a document-not-found error whose pattern begins with `window 2 (window id 5822 at command start)`
- **AND** no tab of any other window is closed

#### Scenario: A tab found by its URL has moved

- **WHEN** user runs `safari-browser close --url work.example/a2`, the resolution finds it as tab 2 of window id 5822, and tab 2 of that window shows another URL when the close script runs
- **THEN** the command fails with a target-changed error
- **AND** no tab is closed

#### Scenario: No targeting flag

- **WHEN** user runs `safari-browser close` with no targeting flag and no `--profile`
- **THEN** the command sends the scripts it sent before this requirement, which name `window 1`

##### Example: references after the resolution

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Target at resolution | Window reference in every later AppleScript |
| --- | --- | --- |
| `close --window 2` | window 2 has id 5822 | `window id 5822` |
| `close --url work.example/a2` | tab 2 of window id 5822 | `tab 2 of window id 5822` |
| `close --window-id 5822 --tab-in-window 2` | window id 5822 | `tab 2 of window id 5822` |
| `pdf --allow-hid --window 2 out.pdf` | window 2 has id 5822 | `window id 5822` |
| `upload --native "input" f.txt --window 2` | window 2 has id 5822 | `window id 5822` |
| `screenshot --window 2 out.png` | window 2 has id 5822 | `window id 5822` |
| `open https://work.example/b1` | tab 1 of window id 6933 shows that URL | `window id 6933` |

##### Example: the URL check before acting

| Flag | URL the resolution read | URL of the tab when the script runs | Result |
| --- | --- | --- | --- |
| `--url work.example/a2` | `https://work.example/a2` | `https://work.example/a2#top` | acts |
| `--url work.example/a2` | `https://work.example/a2` | `https://work.example/a2?x=1` | target-changed error |
| `--url work.example` | `https://work.example/a2` | `https://work.example/other` | target-changed error |
| `--url work.example/a2` | `https://work.example/a2` | `https://work.example/A2` | target-changed error |
| `--url-exact https://work.example/a2` | `https://work.example/a2` | `https://work.example/a2#top` | target-changed error |
| `--url-endswith /a2` | `https://work.example/a2` | `https://other.example/a2` | target-changed error |
| `--url work.example --first-match` | `https://work.example/a2` | `https://work.example/a2` | acts |
| `--url work.example --first-match` | `https://work.example/a2` | `https://work.example/a3` | target-changed error |
| `--url work.example --first-match` | `https://work.example/a2` | `https://work.example/a2#top` | target-changed error |
| `--url-regex 'a[0-9]$'` | `https://work.example/a2` | `https://work.example/a2` | acts |
| `--url-regex 'a[0-9]$'` | `https://work.example/a2` | `https://work.example/a3` | target-changed error |
| `--url-regex` on a URL of 2,500 characters | that URL | a URL with the same first 2,000 characters | acts |
| `--tab-in-window 2` | (not read) | any URL | acts |

#### Scenario: The file dialog for a profile, when its window has closed

- **WHEN** a native upload with `--profile Work` finds its window gone before the page is read
- **THEN** the document-not-found error SHALL list the pages of the profile `Work` that are left, and none of another profile

#### Scenario: A page that is open is gone before it is shown

- **WHEN** `open` with `--profile` finds the page open, and the tab or its window closes before the tab is made current or the window is raised
- **THEN** the document-not-found error SHALL list the pages of that profile only

##### Example: within a profile

- **GIVEN** the profile `Work` with `https://work.example/a1`, `https://work.example/a2` and `https://work.example/b1`, and a window of another profile with pages of `home.example`
- **WHEN** `open --profile Work https://work.example/a2` finds tab 2, and that tab closes
- **THEN** the error lists pages of `work.example` and none of `home.example`

#### Scenario: A window without an id is not counted within the profile twice

- **WHEN** Safari gives no id for the windows, and a command, or a step of a script in the daemon, has `--profile`
- **THEN** every AppleScript after the resolution SHALL name the window that the resolution found, and SHALL NOT count its number within the profile again

##### Example: every command and step

Safari's windows, front to back, belong to the profiles 工作, P and P.

| Flags, with `--profile P` | Window |
| --- | --- |
| `--window 1` | 2 |
| `--window 2` | 3 |
| `--document 2` | 2 |
| `--url w2.example --first-match` | 2 |

##### Example: cases that keep the position

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | State at command start | Window reference |
| --- | --- | --- |
| `close` | as above | `window 1`, scripts unchanged |
| `close --window 2` | the id of window 2 cannot be read | `window 2`, after the one note |
| `screenshot --full --window 2 out.png` | the id of window 2 cannot be read at the start, and Accessibility finds the window with number 5822 there | `window 2` for the bounds and the name, `window id 5822` for the page steps |
| `close --window 5` | as above | the one note, then the document-not-found error it gave before |
| `close --profile Work` | windows 2 and 3 belong to the profile `Work` | `window id 5822` |
| `close --window-id 5822` | the enumeration record of that window carries no id | `window id 5822`: a typed id is never a position |
| a tab found by `--url` | the enumeration record of its window carries no id | `window <n>` |
| `screenshot --profile Work out.png` | windows 2 and 3 belong to the profile `Work` | `window id 5822`: `--profile` alone is a target |
| `pdf --allow-hid --window 2 out.pdf` | the id of window 2 cannot be read, and window 2 closes before the export script runs | `window 2`; the script ends with Safari's own error, not a document-not-found error |

##### Example: checks of a step in a named tab

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window. Each row is one page step of `screenshot --full` after the window was found; the read of a native `upload` makes the same checks.

| Command | What changed since the resolution | The step |
| --- | --- | --- |
| `screenshot --full --url work.example/a1 out.png` | nothing | runs in tab 1 of `window id 5822` |
| `screenshot --full --url work.example/a1 out.png` | tab 1 of window id 5822 was closed; `https://work.example/a2` is now tab 1 and current | does not run: the error names `tab 1 of window id 5822` and says the tab now at that position is not current or does not show the URL the target was found at |
| `screenshot --full --url work.example --first-match out.png` (three tabs match; the first is tab 1 of window id 5822) | that tab was closed; `https://work.example/a2`, which satisfies the same flag, is now tab 1 and current | does not run: the same error (its URL is not the URL the resolution read) |
| `screenshot --full --url work.example/a2 out.png`, when tab 2 is the current tab of window id 5822 | tab 1 of that window was closed, so the named tab is now tab 1 and the window has one tab | does not run: document-not-found, pattern begins `window id 5822 tab 2` |
| `screenshot --full --url home.example/2 out.png`, when tab 2 is the current tab of window id 4711 | tab 1 of that window was closed, so the named tab is now tab 1 and `https://home.example/3` is tab 2 | does not run: the error names `tab 2 of window id 4711` and says that a tab closed or moved to its left also changes the position |
| `screenshot --full --url work.example/a1 out.png` | tab 2 of window id 5822 became current | does not run: the same error |
| `screenshot --full --url work.example/a1 out.png` | tab 1 now shows `https://other.example/` | does not run: the same error |
| `screenshot --full --url-regex 'a1$' out.png` | tab 1 now shows `https://work.example/x/a1`, which the pattern still matches | does not run: the same error (the URL the resolution read is compared) |
| `screenshot --full --window-id 4711 --tab-in-window 1 out.png` | tab 1 of window id 4711 was closed; two tabs are left | runs in the tab now at position 1: a tab named by its position has no URL check |
| `screenshot --full --window-id 6933 --tab-in-window 1 out.png` | window id 6933 has no tab left | does not run: document-not-found, pattern `window id 6933 tab 1` |
| `upload --native "input" f.txt --window-id 5822 --tab-in-window 2`, at the read | tab 2 of window id 5822 was closed; one tab is left | does not run: document-not-found, pattern `window id 5822 tab 2`; not the target-changed error |

The order of the three checks is part of the Example: with one tab left, position 2 is neither there nor current, and the answer is document-not-found.

##### Example: every targeting flag is a target

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window. Windows 2 and 3 belong to the profile `Work`; no window belongs to `Wrok`.

| Command | Result |
| --- | --- |
| `screenshot --profile Work out.png` | resolves the first window of `Work`; the bounds and the name are read from `window id 5822` |
| `screenshot --profile Wrok out.png` | document-not-found before anything is read for a capture; the front window is not captured |
| `screenshot --url-exact https://work.example/a1 out.png` | the bounds and the name are read from `window id 5822` |
| `screenshot --url-exact https://nowhere.example/ out.png` | document-not-found; the front window is not captured |
| `screenshot --url-endswith /1 out.png` | the bounds and the name are read from `window id 4711` |
| `screenshot --url-regex 'work\.example' out.png` (three tabs match) | the ambiguous-match error; the front window is not captured |
| `screenshot --url-exact https://work.example/a2 out.png` | refused: the target is a background tab |
| `screenshot out.png` | no target: the front window, as before this requirement |

##### Example: what a target-changed error says

| Where the check failed | The error says |
| --- | --- |
| before any action of the command (`close`, `pdf`, `open`, the tab script of `upload`) | nothing was done to the tab: no tab was closed or switched, no window was raised, no keystroke was sent |
| `upload`, at the read that follows its tab script or at the first checks of its worker | the tab script had already run, so the tab was made current if it was not; the file input was not clicked and no window was raised |

Each of the two names the target (`window id 5822 tab 2`) and none says that the target was resolved again.

##### Example: markers by number

| Error a script ended with | Result |
| --- | --- |
| any text, ending `(9001)` | target-changed error |
| any text, ending `(9002)` | document-not-found error |
| any text, ending `(9003)` | document-not-found error |
| a System Events error that names a window titled `SB_WINDOW_GONE`, `SB_TARGET_CHANGED` or `SB_TAB_GONE`, ending `(-1728)` | passed through unchanged |
| a Safari error ending `(-1728)`, in a step the command marks as a Safari read | document-not-found error |
| the same error, in any other step | passed through unchanged |

### Requirement: Tab auto-switch before keystroke dispatch

When the resolution names a tab, `pdf` and the native `upload` paths SHALL bring it forward before the menu is used and before the file dialog opens: one AppleScript names the window and the tab as "Window-level commands act on the window they resolved" requires, runs that requirement's URL check when the tab was found by its URL, and makes the tab the window's current tab when it is not (`set current tab of window id <id> to tab <t> of window id <id>`). A tab that is already current is checked and left as it is. `pdf` SHALL do this inside the script that brings the window forward. `upload` SHALL do it in one AppleScript before it opens the file dialog, and SHALL then read the page in that tab, in a script that first makes the three checks of a step in a named tab ("Window-level commands act on the window they resolved"): the tab is still there, it is still the window's current tab, and, when it was found by its URL, it still passes the URL check. When the tab is gone the upload SHALL stop with a document-not-found error; when another tab has become current, or the URL check fails, it SHALL stop with a target-changed error. Either way no file dialog is opened. The worker of the upload SHALL then make the same checks once more in its first Safari block, before it raises the window or touches the page (file-upload). It SHALL NOT make a tab current. `close` and `screenshot` SHALL NOT switch tabs. The tab switch SHALL be classified as a passively interfering side effect transitively authorized by the `--native` or `--allow-hid` opt-in flag.

**Concurrent modification window** (#26 verify P1-3, safari-browser#353): the native-path workflow still spans several AppleScript runs: the resolver's enumeration, the tab switch of `upload`, its read that checks the target exists, and the script that uses the dialog. Safari's windows can change between them. Because every run after the resolution names the window by its id, a window that closed fails the command with a document-not-found error, and a window that moved in the window order is still the one acted on. A window that has fewer tabs than the position the resolution named fails the command with a document-not-found error, for every target that names a tab. A tab that moved inside its window, or whose position another tab took, is caught only for a tab found by its URL; a tab named by its position is not.

#### Scenario: Target URL in background tab of a window

- **WHEN** Safari window 1 has three tabs: `https://github.com/` (current), `https://web.plaud.ai/` (background), `https://news.ycombinator.com/` (background)
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL switch window 1's current tab to the plaud tab
- **AND** SHALL raise window 1 to the front
- **AND** SHALL use the file dialog in the now-active plaud tab

#### Scenario: Target URL already in current tab

- **WHEN** Safari window 1's current tab is already `https://web.plaud.ai/`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL check the tab's URL and SHALL NOT make any tab current
- **AND** SHALL proceed to raise the window and open the file dialog

#### Scenario: close does not switch tabs

- **WHEN** user runs `safari-browser close --url work.example/a2` and that tab is a background tab of its window
- **THEN** no AppleScript of the command makes another tab current

##### Example: tab switch scripts

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Target | What happens to the tab before the menu or the file dialog |
| --- | --- | --- |
| `upload --native "input" f.txt --url work.example/a2` | background tab 2 of window id 5822 | one AppleScript: the URL check on `tab 2 of window id 5822`, then that tab is made current |
| `upload --native "input" f.txt --url work.example/a1` | current tab 1 of window id 5822 | one AppleScript: the URL check on `tab 1 of window id 5822`; no tab is made current |
| `upload --native "input" f.txt --window-id 5822 --tab-in-window 2` | background tab 2 of window id 5822 | one AppleScript, without a URL check; tab 2 is made current |
| `upload --native "input" f.txt --window 2` | window id 5822, no tab named | no AppleScript for this |
| `upload --native "input" f.txt --url work.example/a2`, when tab 1 is made current again after that AppleScript | tab 2 of window id 5822 | the upload stops with a target-changed error; the file input is not clicked |
| `upload --native "input" f.txt --url work.example/a2`, when tab 2 shows another URL after that AppleScript | tab 2 of window id 5822 | the upload stops with a target-changed error at the read; the file input is not clicked |
| `upload --native "input" f.txt --url work.example/a2`, when tab 2 shows another URL between the read and the worker | tab 2 of window id 5822 | the worker stops the upload with a target-changed error; the file input is not clicked |
| `upload --native "input" f.txt --url work.example/a2`, when tab 2 is closed after that AppleScript and window id 5822 has one tab left | tab 2 of window id 5822 | the upload stops at the read with a document-not-found error whose pattern begins `window id 5822 tab 2`; the file input is not clicked |
| `pdf --allow-hid --url work.example/a2 out.pdf` | background tab 2 of window id 5822 | inside the export script, before the window is raised: the URL check, then tab 2 is made current |
| `pdf --allow-hid --window-id 5822 --tab-in-window 2 out.pdf`, when window id 5822 has one tab by the time the export script runs | tab 2 of window id 5822 | the script stops with error number 9003 before any tab is made current or the window is raised; the miss names `window id 5822 tab 2` |
| `pdf --allow-hid --url work.example/a1 out.pdf` | current tab 1 of window id 5822 | inside the export script: the URL check; no tab is made current |
| `close --url work.example/a2` | background tab 2 of window id 5822 | nothing; `close` makes no tab current |

### Requirement: WindowOnlyTargetOptions removal

The system SHALL expose a single `TargetOptions` parser struct to all subcommands, including those previously restricted to `WindowOnlyTargetOptions`. The `WindowOnlyTargetOptions` struct SHALL be removed. Commands that were previously window-only (`close`, `screenshot`, `pdf`, `upload --native`, `upload --allow-hid`) SHALL accept the full four-flag targeting surface through `TargetOptions` and resolve through the native path resolver.

#### Scenario: close command accepts --url

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/`
- **AND** user runs `safari-browser close --url plaud`
- **THEN** the system SHALL resolve `--url plaud` to the plaud tab and its window
- **AND** SHALL close that tab and no other tab
- **AND** SHALL NOT reject the invocation with "WindowOnly only supports --window"

#### Scenario: pdf command accepts --document

- **WHEN** Safari has two documents across two windows
- **AND** user runs `safari-browser pdf --document 2 --allow-hid /tmp/page.pdf`
- **THEN** the system SHALL resolve document 2 to its owning window
- **AND** SHALL raise that window and export through its panel

##### Example: close with each targeting flag

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Tab closed |
| --- | --- |
| `close --url work.example/a2` | tab 2 of window id 5822 |
| `close --document 4` | tab 1 of window id 5822 |
| `close --tab 6` | tab 1 of window id 6933 |
| `close --window 3` | the current tab of window id 6933 |
| `close --window-id 4711 --tab-in-window 3` | tab 3 of window id 4711 |
