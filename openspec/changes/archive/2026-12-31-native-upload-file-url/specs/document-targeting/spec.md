## MODIFIED Requirements

### Requirement: Native path URL resolution to window index

The system SHALL resolve `TargetOptions` into a physical Safari window before any window-scoped AppleScript operation, any keystroke and any file dialog. The resolver SHALL accept all four targeting flags (`--url`, `--window`, `--tab`, `--document`) for window-only primitives (`upload --native`, `upload --allow-hid`, `close`, `pdf`, `screenshot`) and map them to that window's index, to its stable id when one can be read, and, when the flag names a tab, to the position of that tab inside the window, using the following rules:

1. `--window N` (or no flag → front window): window N (or window 1 for the front window). For these primitives `--window N` reaches the resolver already resolved to the window's id by "Window number resolved to its id at command start", unless that id could not be read.
2. `--document N` / `--tab N`: map the Nth entry in Safari's document collection to the physical window that currently owns that document, and return that window's index.
3. `--url <pattern>`: enumerate all Safari documents in window order, select the window whose document URL contains `<pattern>` as a substring, and return that window's index, together with the URL read for the matching tab.

What these primitives do with the result is defined by "Window-level commands act on the window they resolved".

The resolver SHALL execute entirely within a single Swift process invocation (no shell subprocess chaining), and SHALL be stateless across resolver calls within the same process (no caching of prior results).

#### Scenario: Resolver accepts --url for native upload

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/` and one showing `https://github.com/`
- **AND** user runs `safari-browser upload --native "input[type=file]" "/tmp/audio.mp3" --url plaud`
- **THEN** the system SHALL resolve `--url plaud` to the window index of the plaud window
- **AND** SHALL open the file dialog in that resolved window
- **AND** SHALL NOT reject the invocation at validation time

#### Scenario: Resolver accepts --window for backward compatibility

- **WHEN** user runs `safari-browser upload --native "input[type=file]" "/tmp/file.mp3" --window 2`
- **AND** window 2 has id 5822 when the command starts
- **THEN** the system SHALL raise `window id 5822` and use the file dialog in it
- **AND** SHALL NOT reject the invocation at validation time

#### Scenario: Resolver accepts --document for native path

- **WHEN** Safari has three documents spread across two windows
- **AND** user runs `safari-browser screenshot --document 3 /tmp/shot.png`
- **THEN** the system SHALL identify which physical window owns the third document in Safari's document collection
- **AND** SHALL dispatch the screenshot capture against that window

##### Example: what the resolver returns

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Flag | Window index | Window id | Tab in the window | URL read for the tab |
| --- | --- | --- | --- | --- |
| `--url a2` | 2 | 5822 | 2 | `https://work.example/a2` |
| `--url-regex 'home.*/1$'` | 1 | 4711 | 1 | `https://home.example/1` |
| `--document 4` | 2 | 5822 | 1 | (none) |
| `--window-id 5822 --tab-in-window 2` | 2 | 5822 | 2 | (none) |
| `--window-id 5822` | 2 | 5822 | (none) | (none) |

### Requirement: Window ambiguity surfaces deterministic error

When a `--url <pattern>` targeting flag matches the URLs of more than one tab (in one window or in several), the system SHALL reject the invocation with `SafariBrowserError.ambiguousWindowMatch(pattern: String, matches: [(windowIndex: Int, tabIndex: Int, url: String)])`. The error description MUST list every matching window index, tab index and URL (shown as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says) and MUST say that `safari-browser documents` prints the URLs in full, so the user can retarget with a more specific substring or with `--window N --tab-in-window M` (the numbers listed are Safari's own window and tab numbers). Under `--profile` (#370), where the `--window` number counts only that profile's windows, the error SHALL also carry `windowIDs: [Int?]`, one element per match in the order of `matches`, and each listed candidate SHALL name its window's id the way the listings of the requirement "Document not found surfaces discoverable error" do, `[window 2 tab 2 (window id 303)]`, or `(no window id)` for an enumeration record without one; the advice SHALL then be `--window-id W --tab-in-window M`, with or without `--profile`, for a candidate that names an id, and `--window N --tab-in-window M` without `--profile` for one marked `(no window id)`, and SHALL NOT tell the user to copy a listed window number into `--window` with `--profile`. Without `--profile`, `windowIDs` is nil and the listing and advice are unchanged. The system SHALL NOT silently select the first match.

#### Scenario: Multiple windows match URL substring

- **WHEN** Safari has three windows showing `https://web.plaud.ai/file/a`, `https://web.plaud.ai/file/b`, and `https://github.com/`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL throw `ambiguousWindowMatch` with `pattern: "plaud"` and `matches` containing both plaud window indices, tab indices and URLs
- **AND** the error description SHALL contain both `https://web.plaud.ai/file/a` and `https://web.plaud.ai/file/b`
- **AND** the system SHALL NOT perform any keystroke or window raise

#### Scenario: Ambiguity under --profile names window ids

- **WHEN** Safari window 1 belongs to profile `Home` and windows 2 and 3 (ids 303 and 404) to profile `Work`, and window 2's tab 2 and window 3's tab 1 show `https://web.plaud.ai/file/a` and `https://web.plaud.ai/file/b`
- **AND** user runs `safari-browser js --url plaud --profile Work "1"`
- **THEN** the system SHALL throw `ambiguousWindowMatch` whose description lists `[window 2 tab 2 (window id 303)]` and `[window 3 tab 1 (window id 404)]`
- **AND** the description SHALL advise `--window-id W --tab-in-window M` and SHALL NOT advise copying a listed window number into `--window N` with `--profile`

#### Scenario: Specific substring resolves ambiguity

- **WHEN** Safari has three windows as above
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url "plaud.ai/file/a"`
- **THEN** the system SHALL resolve to the window showing `https://web.plaud.ai/file/a` unambiguously
- **AND** SHALL proceed with the upload

### Requirement: Tab auto-switch before keystroke dispatch

When the resolution names a tab, `pdf` and the native `upload` paths SHALL bring it forward before any keystroke and before the file dialog opens: one AppleScript names the window and the tab as "Window-level commands act on the window they resolved" requires, runs that requirement's URL check when the tab was found by its URL, and makes the tab the window's current tab when it is not (`set current tab of window id <id> to tab <t> of window id <id>`). A tab that is already current is checked and left as it is. `pdf` SHALL do this inside its export script. `upload` SHALL do it in one AppleScript before it opens the file dialog, and SHALL then read the page in that tab, in a script that first makes the three checks of a step in a named tab ("Window-level commands act on the window they resolved"): the tab is still there, it is still the window's current tab, and, when it was found by its URL, it still passes the URL check. When the tab is gone the upload SHALL stop with a document-not-found error; when another tab has become current, or the URL check fails, it SHALL stop with a target-changed error. Either way no file dialog is opened. The worker of the upload SHALL then make the same checks once more in its first Safari block, before it raises the window or touches the page (file-upload). It SHALL NOT make a tab current. `close` and `screenshot` SHALL NOT switch tabs. The tab switch SHALL be classified as a passively interfering side effect transitively authorized by the `--native` or `--allow-hid` opt-in flag.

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

| Command | Target | What happens to the tab before any keystroke or file dialog |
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

### Requirement: Window number resolved to its id at command start

The commands in the closed list below SHALL resolve `--window <n>`, and `--window <n> --tab-in-window <m>`, to the stable id of the window that is the `n`-th window when the command starts, once, after the command's own argument checks and before any other Apple event of the command, and SHALL then address that window as `--window-id <id>` addresses it (see "Target a window by its stable id"): without `--tab-in-window`, the current tab of that window at each Apple event; with `--tab-in-window <m>`, `tab <m> of window id <id>`, where `<m>` stays a position inside that window at each Apple event (#188). No AppleScript sent after the id was read SHALL address the target window by its position; an enumeration that lists every window is not addressing the target. `--window <n>` keeps its meaning: `n` counts windows from the front, and with `--profile <name>` it counts only that profile's windows, at the moment the command starts. Nine checks SHALL be made before the pin, and so before Safari is contacted; the list is closed, and only these nine are moved or kept in front of it: (1) a `scroll` direction; (2) a `set media` scheme; (3) a `press` with no key name; (4) a `find` locator; (5) an `exec` script whose `--script` file does not exist, or that does not parse or exceeds `--max-steps`; (6) `upload`'s check that the file exists; (7) `upload`'s 10 MB limit, when it takes its JavaScript path by default (with `--js` that limit is checked at parse time); (8) `pdf`'s refusal when `--allow-hid` is absent, and its checks of the destination; (9) `screenshot`'s checks of the GUI session, of the Screen Recording permission, and of Accessibility when `--element` or `--content-only` is given. The daemon's validation of a script-run request (its envelope, its script, and whether a step's command and arguments are ones it runs in-process) also comes before the attempt the daemon makes; it belongs to script-exec and is not part of this list. `find` still makes its action check ("Action must be click or fill") and its text check ("fill action requires text argument") after its lookup has run in Safari, as it did before this requirement, which does not cover them. Checks made by ArgumentParser's `validate()` run at parse time and are not part of this rule.

Without `--profile`, the id SHALL be read with one query that names window `n` (with `--tab-in-window <m>`, the same query SHALL also read the window's tab count, and the id SHALL be used only when `1 <= m <= tab count`); the query SHALL NOT probe for dialogs. With `--profile`, the id SHALL be the one a single profile-scoped enumeration reads for that window (for `--tab-in-window <m>`, the enumeration's tab `m` of that window), without a dialog probe; that enumeration SHALL be the profile check for the whole command, and later Apple events of the command SHALL NOT enumerate again to check the id against the profile (a window's profile does not change while it is open). Only a check made by the process that sends the Apple events SHALL count as that check. The private record of `<n>` that `exec` hands to each step with `--window-id <id>` words a miss; it SHALL NOT be taken as proof that the id belongs to the profile, whether it arrives in a command's arguments or in a request to the daemon. An id that arrives with that record under `--profile` SHALL be checked against the profile by its receiver before anything is read from or written to that window: once, when the command starts, by a command in the closed list below; once per request, by the daemon when it runs a script, and before the tab-ownership marker reads the title when the request carries one; and, by a command outside the list, exactly as a `--window-id <id>` the user typed is checked.

When the id cannot be read — no `n`-th window, a window with no tab, a tab `m` outside the window, an enumeration record without a window id, or, without `--profile`, a query that does not answer — the command SHALL keep the positional target, so that its first step fails, or runs, exactly as it did before this requirement, and SHALL write one note to stderr saying that `--window <n>` is looked up by its position at each step. `exec` is the one exception to the note: it SHALL NOT write the note for its own failed read, because the daemon, or the command of each step, makes an attempt of its own (see script-exec, "Shared target resolution"); the note is then written only by the one whose attempt fails too. What `exec` writes instead, when more than one step makes an attempt, is in script-exec as well. `js` and `wait`, which read the id themselves together with the current tab, SHALL write the same note when that gives none and they go on with the position, inside and outside a script (#377). Under `--profile`, an enumeration that times out or fails SHALL be reported as the command's error, not retried by the first step; for `exec` that command is `exec` itself, so no step runs and no per-step result is printed (see script-exec, "Shared target resolution"). `tab is-marked` and `tab unmark` SHALL report it with the exit status they give any other error, 2, and never with 1, which `tab is-marked` gives for a tab that carries no marker; the same holds for an id of another profile refused at command start. A cancelled command SHALL stop instead.

When the window whose id was read closes before a later step, or the tab `m` of it is gone, that step SHALL fail with a document-not-found error and SHALL NOT act on the window now in position `n`, on the front window, or on any other window. The error's pattern SHALL begin with `window <n> (window id <id> at command start)` (with `--tab-in-window`, `window <n> tab <m> (window id <id> at command start)`); it SHALL end with ` (profile: "<name>")` in two cases only, a closed list: (1) the check against `--profile` of an id at command start fails, because the id is not one of that profile's windows (this is what an `exec` step, or the daemon, reports for an id of another profile), and (2) a `js`, `wait` or `save-pdf` step under `--profile` cannot read the window's current tab. A pinned window that closes after the pin SHALL NOT get the suffix. The error's listing and hint SHALL be those of item 8 of "Document not found surfaces discoverable error". `js`, `wait` and `save-pdf` steps of an `exec` run that receive the resolved id SHALL name `<n>` the same way. So SHALL the error of these three that the tab of `--window <n> --tab-in-window <m>` is not there any more: they read its window's id when they start. Commands that resolve `--profile` once and pass no profile to their later calls (`get text`, `get html`, `save-image`, `upload` on its JavaScript path, `open`) list, for a window that is gone, the note of a window that is gone, not the profile's tabs.

The commands are a closed list: `back`, `check`, `uncheck`, `click`, `close`, `console`, `cookies get`, `cookies set`, `cookies clear`, `dblclick`, `drag`, `errors`, `fill`, `find`, `focus`, `forward`, every `get` subcommand, `highlight`, `hover`, every `is` subcommand, every `mouse` subcommand, `open` when it navigates (not `--new-tab` or `--new-window`), `pdf`, `press`, `reload`, `save-image`, `screenshot`, `scroll`, `scrollintoview`, `select`, `set media`, `snapshot`, every `storage` subcommand, `tab is-marked`, `tab unmark`, `type`, `upload`, and `exec` (only when some step, or the tab-ownership marker, uses the exec-level target). `close`, `pdf`, `screenshot`, and `upload` on its native paths then act as "Window-level commands act on the window they resolved" requires. The exceptions are also a closed list, each for its own reason: `js`, `wait` and `save-pdf` already resolve `--window <n>` once at command start and additionally require the current tab not to change; `tabs`, `tab focus`, `tab new` and `open --new-tab` read the window's id themselves before acting, and `exec` runs none of them (nor `tab <n>`, `open` or `close`) as a step, so none of them receives the id `exec` read (script-exec, Phase 1 command coverage; safari-browser#377); `tab <n>` with `--window <n>` and no `--profile` switches the tab in a single Apple event that names the window by its position (with `--profile` it uses the id the profile-scoped enumeration read); `pdf-cache get` reads one tab URL through a seam its tests inject, and nothing after it addresses the window; `open --new-window`, `documents` and `wait <ms>` read or act on no existing tab; and a command given no targeting flag keeps the front window, looked up at each Apple event (safari-browser#287), except `open --replace-tab`, which reads the id of the front window once (navigation, "Open URL in current tab"). A command added later that composes the shared targeting options SHALL resolve `--window <n>` this way or be added to this list of exceptions.

`click --mark-tab` (and `--mark-tab-persist`) SHALL resolve the id before it reads and rewrites the title, so the wrap, the click and the unwrap address the same window by id. Five rules of this requirement do not hold for it, a closed list, because its click goes to the tab that was marked (tab-ownership-marker, "The click goes to the marked tab"): (1) `<m>` is a position only until the tab is marked, and the click follows the tab when it moves in its window and shows the address that it had or one that the URL flag matches; (2) the current tab is settled before the mark, and the click goes to it also when another tab is the current one by then; (3) when the tab or its window is gone after the mark, the error is that the marked tab was not found again, not a document-not-found error, which it is when a tab that was named by its number is gone before the mark; (4) without `--window`, the id of the window is read before the mark too, for a command without a target as for `--profile` or `--window-id`; (5) when the id cannot be read, the command does not go on with the position: nothing is marked and nothing is clicked (tab-ownership-marker, "Ephemeral marker default"), and the note about the position is written as for any command. The tab-ownership marker of `exec` settles its tab in the same way.

`save-image` checks its target once before it reads the element. For `save-image --window <n>` without `--tab-in-window` and without `--profile`, that check SHALL be one query that names the window by the id read at command start and asks for its position, bounded at 2 seconds, and SHALL NOT enumerate the windows. A not-found answer to that query SHALL be the document-not-found error above, with the note of a window that is no longer open. Any other failure of it (a timeout, for instance) SHALL be the command's error, and the element SHALL NOT be read; before this requirement a failed id read at that point was ignored and the command went on.

The id read at command start is not carried to the next command: a second command started with `--window <n>` reads the `n`-th window again.

#### Scenario: A window raised mid-command does not redirect later steps

- **WHEN** user runs `safari-browser click --mark-tab --window 2 "#go"`
- **AND** window 2 has id 4711 when the command starts
- **AND** another window is raised to position 2 after the first Apple event
- **THEN** the title is read and wrapped, the element is clicked, and the title is unwrapped in `window id 4711`
- **AND** no AppleScript sent after the id was read addresses `window 2`

##### Example: upload without a flag while a window is raised

- **GIVEN** window 202 as the second window
- **WHEN** `upload <selector> <file> --window 2` runs without `--native` and `--allow-hid`
- **THEN** each JavaScript of it names window 202 by its id

#### Scenario: A window closed mid-command fails closed

- **WHEN** user runs `safari-browser get text --window 2 "#log"`
- **AND** window 2 has id 4711 when the command starts and closes before the text is read
- **THEN** the command fails with a document-not-found error whose pattern is `window 2 (window id 4711 at command start)`
- **AND** no text is read from the window now in position 2 or from the front window

#### Scenario: A tab of a window number

- **WHEN** user runs `safari-browser get url --window 1 --tab-in-window 3`
- **AND** window 1 has id 4711 and five tabs when the command starts
- **THEN** every reference after the id was read is `tab 3 of window id 4711`

#### Scenario: The id cannot be read at command start

- **WHEN** user runs `safari-browser get url --window 5` and Safari has two windows
- **THEN** the command writes one note that `--window 5` is looked up by its position, keeps it as a position, and fails with the document-not-found error that lists the open windows, as it did before this requirement

##### Example: the note of js and wait

- **GIVEN** `js --window 2 "1"` and `wait --window 2 --js "1"`
- **WHEN** the read of the id does not answer
- **THEN** each writes the note once
- **AND** when it answers, neither does

#### Scenario: A tab outside the window at command start

- **WHEN** user runs `safari-browser get url --window 1 --tab-in-window 9` and window 1 has three tabs
- **THEN** the command keeps the positional target and fails with the document-not-found error it reported before this requirement

#### Scenario: Window number within a profile

- **WHEN** user runs `safari-browser click --mark-tab --window 1 --profile Work "#go"`
- **AND** the first window of the profile `Work` is Safari's window 3, whose id is 4711
- **THEN** the id 4711 is read from one profile-scoped enumeration at command start
- **AND** the title reads and writes and the click address `window id 4711` without enumerating the windows again

#### Scenario: A resolved id of another profile is refused by its receiver

- **GIVEN** window id 4711 belongs to profile `Home`
- **WHEN** the daemon receives a script-run request whose target is `--window-id 4711` with the private record of window number 1 and `--profile Work`
- **THEN** no step SHALL read from window 4711 and its title SHALL NOT be rewritten
- **AND** each step that uses the request's target SHALL fail with a document-not-found error whose pattern is `window 1 (window id 4711 at command start) (profile: "Work")`; a request that carries the tab-ownership marker SHALL fail as a whole with that error
- **AND** the same arguments given to `get url` SHALL fail the same way before any tab is read

#### Scenario: A stuck Safari under a profile

- **WHEN** user runs `safari-browser get url --window 1 --profile Work` and the enumeration at command start times out
- **THEN** the command fails with that timeout after one enumeration

#### Scenario: The marker probes keep their exit status when the pin fails

- **WHEN** user runs `safari-browser tab is-marked --window 1 --profile Work` or `safari-browser tab unmark --window 1 --profile Work` and the enumeration at command start times out
- **THEN** the command exits with status 2 and reads no title
- **AND** `tab is-marked` SHALL NOT exit with status 1, which means the tab carries no marker

#### Scenario: save-image cannot read the position of the pinned window

- **WHEN** user runs `safari-browser save-image out.png --element img --window 2`, window 2 has id 4711 when the command starts, and the query for the position of window id 4711 times out
- **THEN** the command fails with that timeout and reads no element

#### Scenario: A window-level miss that nothing checked

- **WHEN** user runs `safari-browser get url --window 2`, window 2 has id 4711 when the command starts, and the read of the current tab of window id 4711 answers that the object was not found
- **THEN** the command fails with a document-not-found error whose pattern is `window 2 (window id 4711 at command start)`
- **AND** its one note says that the window, or its current tab, could not be found, and does not say that the window is no longer open
- **AND** no AppleScript is sent after the failed read

#### Scenario: open --replace-tab reads the id of the front window once

- **WHEN** user runs `safari-browser open <url> --replace-tab` with no targeting flag
- **THEN** the id of the front window is read once, and the page is loaded in the current tab of the window with that id

##### Example: the front window has id 101

- **GIVEN** the front window has id 101
- **WHEN** user runs `safari-browser open https://n.example/ --replace-tab`
- **THEN** the id of window 1 is read by one AppleScript, and the script that loads the page addresses `window id 101` and not `window 1`

#### Scenario: Other targeting flags are not resolved

- **WHEN** user runs a listed command with `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--document`, `--tab`, `--window-id`, `--profile` alone, or no targeting flag
- **THEN** no AppleScript is sent to resolve a window id before the command's own steps
- **AND** with `--mark-tab` or `--mark-tab-persist` one is, before the mark, unless `--tab-in-window` is given too
- **AND** `open --replace-tab` without a targeting flag reads one id, as the scenario before this one says

#### Scenario: A window-level command resolves the window number at command start

- **WHEN** user runs `safari-browser close --window 2`, `safari-browser pdf --allow-hid --window 2 out.pdf`, `safari-browser upload --native "input" f.txt --window 2` or `safari-browser screenshot --window 2 out.png`
- **AND** window 2 has id 5822 when the command starts
- **THEN** the id is read once, before any other Apple event of the command
- **AND** no AppleScript sent after it names `window 2`

##### Example: window-level commands and the window number

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | What happens after the first AppleScript | Result |
| --- | --- | --- |
| `close --window 2` | window 3 is raised to the front, so window id 5822 is now window 3 | the close script names `window id 5822` |
| `close --window 2` | window id 5822 closes | document-not-found with the pattern `window 2 (window id 5822 at command start)`; nothing is closed |
| `close --window 2 --tab-in-window 2` | nothing | the close script names `tab 2 of window id 5822` |
| `pdf --allow-hid --window 2 out.pdf` | nothing | the export script names `window id 5822` and never `window 2` |
| `upload --native "input" f.txt --window 2` | nothing | the read that checks the target and the script of the worker name `window id 5822` |
| `screenshot --window 2 out.png` | nothing | the bounds and the title are read from `window id 5822` |
| `close --window 2`, when the id of window 2 cannot be read | nothing | one note; the close script names `window 2` |
| `close --window 1 --profile Work` (windows 2 and 3 belong to `Work`) | nothing | the windows are enumerated once in the whole command; the close script names `window id 5822` |

### Requirement: Window-level commands act on the window they resolved

`close`, `pdf`, `screenshot`, `upload` on its native path (`--native` or `--allow-hid`), and `open` when it reveals an existing tab SHALL, once their target is resolved, name the target window as `window id <id>` in every AppleScript they send afterwards, where `<id>` is the id the resolution read for that window. After the resolution no AppleScript of the command SHALL name the target window by its position (`window <n>`), and none SHALL reach the target window through Safari's `front window`, except inside a check that stops the command unless `id of front window` is `<id>`. An enumeration that lists every window does not name the target, and neither does the new tab `open` creates in the front window when it leaves a window on another Space alone. The steps a System Events block performs on the file sheet of the front window are outside this sentence; that check is what guards them (see file-upload and pdf-export).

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

One kind of step is outside the paragraph above: the owner checks of `pdf`'s export script, which run from the end of its first Safari block on (also before the save sheet is on screen), and those of `upload`'s worker after its first Safari block (pdf-export, file-upload). An owner check that fails stops the script with the script's own error: it names what changed and, for `pdf`, once a save dialog can be open, asks to cancel it. That error is not a document-not-found error.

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

### Requirement: Document not found surfaces discoverable error

When the user supplies a target flag that does not match any document (URL substring not found, window index out of range, document index out of range), the system SHALL throw `SafariBrowserError.documentNotFound(pattern: String, availableDocuments: [String])`. The error description MUST list the tabs the miss is about — every tab for an unscoped miss; for a scoped miss fewer (a miss on one window's tab lists that window's tabs, a window-level miss lists each window's current tab) — each with its URL shown as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says, and, whenever it lists any URL, MUST say that `safari-browser documents` prints the URLs in full (an empty listing has no URL to say it about), so the user can correct their target from the listing or, when the difference is in a query, from `safari-browser documents`. A missing window named by `--window-id` is the exception: it names one window and SHALL list no tab, except that with `--profile` it SHALL list that profile's windows, a window whose enumeration record has an id by that id and one whose record has none by Safari's number, marked `(no window id)`. A `--window N` that was resolved to its window id at command start (see "Window number resolved to its id at command start") and whose window or tab is gone later in the command is item 8 below, not item 2. When the system enumerates Safari again to list what is open after a miss and that enumeration fails, the listing SHALL be one note saying that the open tabs could not be listed, naming only the kind of failure (an AppleScript error code, a timeout, a malformed list) and never the error's own text; it SHALL NOT say that no document, or no window of a profile, is open, and the hint SHALL NOT say that listed entries carry coordinates (#362).

With `--profile`, `--window N` counts only that profile's windows, while a listing shows Safari's own window numbers, so a number copied from a listing into `--window N` with `--profile` can select another window (#362). When the target carries `--profile` (for item 2, when the target carries it or its caller passes it beside the target), the listings of the following misses SHALL name each listed window's id beside Safari's own window number (`window 3 tab 1 (window id 4711): …`), and an entry from an enumeration record that carries no id SHALL say `(no window id)` instead. Their hint SHALL NOT point at `--window N` with `--profile`, and SHALL say how each kind of entry is targeted: an entry that names an id with `--window-id W`, adding `--tab-in-window M` where the entry names a tab, with or without `--profile` (for item 7, without `--profile` or with the profile its brackets name); an entry marked `(no window id)` with `--window N`, adding `--tab-in-window M` where the entry names a tab, without `--profile`. When every entry names an id the hint gives only the first way, when no entry does only the second, and when the listing has both kinds of entry it gives both, each for its kind:

1. a resolved tab whose window is no longer there when the resolver checks it again: a `.resolvedTab` or `.anchoredCurrentTab` target that re-enters the resolver (`listing(_:within:scope:)`);
2. a tab that disappeared during a command, as `runTargetedAppleScript` translates the error, when the target carries the profile or its caller passes the profile beside a target that does not. The callers that pass it are these, and only these: `get url`, `get title` and `get source`; the bridge's text read (`getCurrentText`), which passes the profile so that the bridge treats it as it treats the three readers above, although no command passes a profile to it: the `get text` command resolves its target before calling it and passes none, so `get text` itself is unchanged (see the #368 exception); the JavaScript dispatch of `doJavaScript` for a `--window N` or `--window N --tab-in-window M` target that is still a position because its window id could not be read at command start (#354); and, for every step after their resolution, the window-level commands of "Window-level commands act on the window they resolved": `close`, `pdf`, `screenshot`, `upload` on its native paths, and `open` when it shows a page that is open. The miss line of this translation repeats the target as it was given to the translation: what was typed, which for `--window N --profile P` is the profile's ordinal while the entries show Safari's numbers; or, for those window-level commands, the target their resolution produced, which is `window id W`, or `window id W tab T` (followed by ` (matched: …)` for a tab found by its URL), the pattern of item 8 for a `--window N` resolved at command start, and Safari's own window number only in the cases of that requirement that keep the position. When such a command was given `--window-id W` (with or without `--tab-in-window T`) or `--profile` alone, and carries `--profile`, the miss is the `--window-id` miss of the first paragraph: its pattern ends with ` (profile: "P")` and it lists that profile's windows by id, or, when window `W` is still open and belongs to the profile but has no tab at the position named, that window's tabs, each with the window's id. A tab found by `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab` or `--document` under `--profile` is a resolved tab that carries the profile: its miss has no such suffix and lists that profile's tabs with their window ids, as item 1 does;
3. a URL target (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) that matches no tab;
4. `--window N --tab-in-window M` whose tab number is out of range in that window;
5. `--document N` with `N` below 1, which only a direct caller of the resolver can produce: the command line rejects `--document` below 1 before any target is resolved;
6. `--document N` beyond the last tab, whose entries name windows, not tabs;
7. a target other than `--window-id` whose `--profile` matches no open window when the resolver filters the windows by profile (`pickNativeTarget`). Its listing names every open window, each with its id and then its profile in brackets, or `[(no profile)]` for a window that has none (no `--profile` selects such a window) (`window 2 (window id 303) [Work]: …`). The id, or `(no window id)`, comes before the bracketed profile because the profile is read from the window name and the title of the current tab (window-enumeration), and when the two do not fit, part of a page title can be taken for it, which can hold any text: the hint SHALL read which entries carry an id only from the text before the bracket, which the system writes from numbers, so that no profile name (one that spells `] (window id 999): `, or one that holds a line separator) changes which ways to retarget the hint gives (#374). Its hint says that no window of that profile is open; when some listed window has a profile, that the listed windows belong to other profiles and to check the `--profile` name against them, and when none has, that none of them has a profile and no `--profile` selects them; when some listed entry names an id, that `--window-id W` selects that window without `--profile`, or, where its brackets name a profile, with that profile (not with the `--profile` that was given, which matches no window); and that an entry without an id is targeted with `--window N` without `--profile`. When no entry names an id, the hint gives only that last way. The other misses for a profile with no open window (a `--window-id` target, the translation in item 2, a resolved tab that carries the profile, and `tabs` when the profile's last window closes during the command and its record carried an id; when the record had none, `tabs` resolves what was typed again and gets this item's listing) list only the note `(no window of profile "P" is open)`, under the last exception below.
8. a `--window N` or `--window N --tab-in-window M` target resolved to its window id at command start whose window or tab is gone later in the command (#354). Its pattern names what was typed and the id, `window N (window id W at command start)` or `window N tab M (window id W at command start)`. A tab that is gone from a window that is still open lists that window's tabs, with or without `--profile`. A window that is gone lists, when the caller passes the profile beside the target (the callers of item 2 and every command that passes `--profile` to each call), that profile's tabs, or the note `(no window of profile "P" is open)`; without the profile it lists one note, which says that the command did not move on to the window now in that position and is one of two, a closed list: (i) when a lookup that names only the window did not find it (a read of its position, or an enumeration), the note says the window is no longer open; (ii) when the failed step named the window's current tab and nothing is looked up afterwards (a target without `--tab-in-window`), the note says that the window, or its current tab, could not be found, because a window that has no tab gives that step the same answer. When the listing of a pinned miss holds only notes, its hint is one of three, a closed list, and each points at `safari-browser documents` and says the command did not move on to the window now in that position: (a) the listing says the current tab could not be read (the anchor of `js`, `wait` or `save-pdf` got no answer): the window could not be read just now, and nothing says it closed; (b) the pattern names a tab: the window is no longer open, or no longer has that tab; (c) otherwise: the window is no longer open, or its current tab could not be found (the note above the hint says which of the two is known). A listing whose follow-up enumeration failed gets the hint of the scenario "the enumeration after a miss fails" instead, whatever the pattern.

This list is closed: no other listing is promised to name window ids, by analogy or otherwise. These listings under `--profile` do not, each for its own reason:

- the window-out-of-range misses of `--window N` and `--window N --tab-in-window M` label each window by the profile's own ordinal, adding `(Safari window N)` where the two differ, and `--window N` takes that ordinal correctly under `--profile`; their hint asks for `--window N` alone (see the paragraph on entries that name a window below);
- a `--window-id` miss under `--profile` (whose listing `tabs` also reports when the window it read closed) and `--window-id W --tab-in-window M` with a tab out of range name each window that has an id by that id alone (`window id 303: …`), with no Safari number beside it. A record without an id is named by Safari's number instead (`window 3 (no window id): …`), and the hint treats these entries as it treats the entries of the list above, with and without an id;
- the translation for callers that hand it a positional target without the profile, which are not yet scoped; they list every profile's tabs with Safari's numbers. Since #353 the native `upload` path (the tab script and the read that checks the target; its worker holds an id) and the window read of `screenshot` are not among them when they name the window by its id: they pass the profile, as item 2 says. When no id is available for the window (the second case of "Window-level commands act on the window they resolved" that keeps the position), the native `upload` read and `screenshot`'s two positional reads still hand the translation Safari's window number without the profile. The follow-up reads (length, progress, chunks, cleanup) of a large JavaScript result (`doJavaScriptLarge`, which `snapshot` uses) were such callers until #372; they now receive the target that the call resolved within the profile before it stored the result (the requirement "A large JavaScript result under a profile resolves a positional target once"). Where that resolution is still a position, because the enumeration record carries no window id, a miss that those reads report lists every profile's tabs with Safari's numbers, as before;
- `ambiguousWindowMatch` is a different error, and it is outside the scope of #362 by the maintainer's decision. Under `--profile` its candidates still show Safari's numbers beside advice about `--window N`, which is tracked in #370;
- the translation in item 2 for a target that `--profile` resolved to a position because its enumeration record carries no window id, when the target reaches the translation without the profile (as through `get text`): it lists every profile's tabs with Safari's numbers and no ids (#368);
- the listing that the `--first-match` fallback gives when nothing matches names every window, not only the profile's, and it is reached only after the profile's windows matched more than once, so it is not reached;
- a listing that is empty or made only of notes, such as `(no window of profile "P" is open)`, names no window and so no id. The hint of such a positional miss cannot name ids either: it says that no tab is listed, to read coordinates from `safari-browser documents` and to use `--window N --tab-in-window M`, or `--window N` alone when the miss names a window and no tab (`window 4`), warning that under `--profile` N counts only that profile's windows.

A positional hint for entries that carry no window id SHALL name `--tab-in-window M` only where an entry names a tab (#371). When every entry names a tab (`window 2 tab 1: …`) it asks for `--window N --tab-in-window M`, as before. When no entry names a tab (a window number out of range, whose entries are `window 1: …` or `window 1 (Safari window 2): …`, and `--document N` beyond the last tab without `--profile`, whose entries are `window 1: … (1 tab(s))`) it SHALL say that each entry names a window, not a tab, and ask for `--window N` alone, the number after `window` in the entry; for a `--document N` miss it also says how `--document N` numbers the tabs. A listing with both kinds of entry, which no producer builds, asks for `--window N`, adding `--tab-in-window M` where the entry names a tab. `tabs` accepts `--window N` and `--window-id W` and rejects `--tab-in-window`; `tabs --window N` for a window that is not open, with or without `--profile`, and `tabs --window N` with no Safari window at all SHALL get a hint that does not name `--tab-in-window`. (A `tabs` miss whose listing holds an entry marked `(no window id)` still gets the hint for such entries, which adds `--tab-in-window M` where the entry names a tab; none of its entries does.)

Under `--profile`, the listings of items 1 to 5 and 8 have no tab to name when the windows they are about have no tabs. Such a listing SHALL NOT be passed empty, because an empty listing renders as `(no Safari documents are currently open)`, a claim nobody checked: Safari has windows open, that profile's among them (#373). (The listing of item 7 is empty only when Safari has no window at all, and stays empty.) It SHALL be one note that says what the enumeration found. A listing of the profile's tabs (items 1, 2, 3 and 5, and the gone window of item 8) SHALL be `(no window of profile "P" has a tab)` when windows of the profile are open and none has a tab; the translation in item 2 SHALL say `(no window of profile "P" is open)` only when the enumeration lists no window of that profile. A listing of one window's tabs (item 4, `--window-id W --tab-in-window M` with a tab out of range, and the open window of item 8) SHALL be `(the window has no tabs)` when that window has none. These notes begin with `(`, so the hint is the one a listing without entries gets. Without `--profile` an empty listing is unchanged: it still renders as `(no Safari documents are currently open)`, also when it is the listing of one window that has no tabs while other windows have some.

#### Scenario: URL substring with no matching document

- **WHEN** Safari has documents `[https://web.plaud.ai/, https://platform.claude.com/]`
- **AND** user runs `safari-browser get --url xyz url`
- **THEN** the system SHALL throw `documentNotFound` with `pattern: "xyz"` and `availableDocuments` listing both URLs
- **AND** the error description SHALL contain both `https://web.plaud.ai/` and `https://platform.claude.com/`

#### Scenario: Window index out of range

- **WHEN** Safari has one window
- **AND** user runs `safari-browser get --window 5 url`
- **THEN** the system SHALL throw `documentNotFound` identifying the requested window index
- **AND** the error description SHALL list available windows

#### Scenario: a window number out of range asks for a window only

- **WHEN** Safari has three windows
- **AND** user runs `safari-browser tabs --window 9`
- **THEN** the listing names each window, as in `window 1: …`
- **AND** the hint says that each entry names a window, not a tab, and asks for `--window N`
- **AND** the hint does not name `--tab-in-window`, which `tabs` rejects

#### Scenario: a tab number out of range still asks for a window and a tab

- **WHEN** Safari window 2 has two tabs
- **AND** user runs `safari-browser get --window 2 --tab-in-window 99 url`
- **THEN** the listing names the two tabs of window 2, as in `window 2 tab 1: …`
- **AND** the hint asks for `--window N --tab-in-window M`

#### Scenario: a miss under a profile names window ids

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404
- **AND** user runs `safari-browser get --url xyz --profile Work url` and no tab of `Work` matches
- **THEN** the listing names `window 2 tab 1 (window id 303): …` and the other tabs of `Work` the same way, and no tab of another profile
- **AND** the hint points at `--window-id W --tab-in-window M`
- **AND** `--window-id 303 --tab-in-window 1 --profile Work` selects the tab the first entry names

#### Scenario: a profile whose windows have no tabs

- **WHEN** the windows of the profile `Work` are open and none of them has a tab, and a window of another profile has tabs
- **AND** user runs `safari-browser get --url xyz --profile Work url`
- **THEN** the listing is the one note `(no window of profile "Work" has a tab)`
- **AND** the error does not say that no Safari documents are open, nor that no window of the profile is open

#### Scenario: a tab that disappeared while the profile's windows have no tabs

- **WHEN** a command's target under `--profile Work` is gone when the command reads it, and the enumeration that follows lists a window of `Work` that has no tabs
- **THEN** the listing is the one note `(no window of profile "Work" has a tab)`, not `(no window of profile "Work" is open)`

#### Scenario: a profile with no open window lists the others with their ids

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and no window of the profile `Wrok` is open
- **AND** user runs `safari-browser tabs --profile Wrok`
- **THEN** the listing names every open window with its id and its profile, as in `window 2 (window id 303) [Work]: …`
- **AND** the hint says that no window of that profile is open and points at `--window-id W`, not at refining a `--url` substring and not at `--window N`
- **AND** `--window-id 303`, with or without `--profile Work`, selects Safari window 2

#### Scenario: a profile name that spells an id label does not change the hint

- **WHEN** no window of the profile `Wrok` is open, and the one open window has no window id in its enumeration record and a window name that gives it the profile `x] (window id 999): y`
- **AND** user runs `safari-browser tabs --profile Wrok`
- **THEN** the listing is `window 1 (no window id) [x] (window id 999): y]: …`
- **AND** the hint does not offer `--window-id W`, and says that the listed window is targeted with `--window N` without `--profile`

#### Scenario: a profile name that holds a line separator keeps both ways to retarget

- **WHEN** no window of the profile `Wrok` is open, one open window has a window id and another has none, and both have a profile name that holds U+2028
- **THEN** the hint gives `--window-id W` for the entry that names an id and `--window N` without `--profile` for the entry marked `(no window id)`

#### Scenario: the enumeration after a miss fails

- **WHEN** a command's target was found, is gone when the command reads it, and the enumeration that would list the open tabs fails with AppleScript error -1712
- **THEN** the error lists one note saying the open tabs could not be listed, with `AppleScript error -1712`
- **AND** the error does not say that no document is open, nor that no window of a profile is open, and contains no text of the AppleScript error message

#### Scenario: the enumeration after a miss comes back malformed

- **WHEN** a command's target is not found and the enumeration that would list the open tabs fails with `windowEnumerationCorrupt`
- **THEN** the error lists one note saying the open tabs could not be listed, naming a malformed list
- **AND** the note contains no text of the corruption reason

#### Scenario: a pinned window that closes under a profile lists the profile's tabs by id

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and user runs `safari-browser get url --window 2 --profile Work`
- **AND** window 404 closes after the command read its id and before it reads the URL
- **THEN** the pattern is `window 2 (window id 404 at command start)`, the listing is `window 2 tab 1 (window id 303): …` and the other tabs of `Work`, and no tab of another profile
- **AND** the hint points at `--window-id W`, not at `--window N`

##### Example: misses of window-level commands under a profile

Safari's windows, front to back: window 1 has id 4711, belongs to the profile `Home` and has tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Windows 2 and 3 belong to the profile `Work`. Tab 1 is the current tab of each window.

| Miss worded for | State when it is worded | Pattern | Listing |
| --- | --- | --- | --- |
| `window id 5822`, with `--profile Work` | window id 5822 is closed | `window id 5822 (profile: "Work")` | `window id 6933: https://work.example/b1` |
| `window id 5822 tab 2`, with `--profile Work` | window id 5822 is closed | `window id 5822 tab 2 (profile: "Work")` | `window id 6933: https://work.example/b1` |
| `window id 5822 tab 2`, with `--profile Work` | window id 5822 is open with one tab | `window id 5822 tab 2 (profile: "Work")` | that window's one tab, `… (window id 5822): https://work.example/a1` |
| `window id 5822`, with `--profile Work` | only window 1 is open | `window id 5822 (profile: "Work")` | `(no window of profile "Work" is open)` |
| `window id 4711 tab 9`, with `--profile Work` | all three windows are open | `window id 4711 tab 9 (profile: "Work")` | the two windows of `Work`, by id; no tab of `Home` |
| `window id 5822`, without `--profile` | window id 5822 is closed | `window id 5822` | one note; no AppleScript is sent to list anything |
| `close --window-id 5822 --profile Work` | window id 5822 closes after the resolution | `window id 5822 (profile: "Work")` | `window id 6933: https://work.example/b1`; nothing is closed |
| `close --profile Work` | window id 5822 closes after the resolution | `window id 5822 (profile: "Work")` | `window id 6933: https://work.example/b1`; nothing is closed |
| `close --document 2 --profile Work` (tab 2 of window id 5822) | window id 5822 closes after the resolution | `window id 5822 tab 2`, with no suffix | `window 2 tab 1 (window id 6933): https://work.example/b1`; nothing is closed |

### Requirement: No tab in front

When a command without a targeting flag and without `--profile` asks Safari for the page in front and Safari answers that it could not find it (the error numbers -1719 and -1728, and -10006 for `open --replace-tab`, which sets the page), the system SHALL ask how many windows there are and how many tabs the front window has. `pdf` and the file dialog of `upload` SHALL ask this before they announce or do anything. The file dialog of `upload` without a targeting flag and without `--profile` is for the window that is in front when the command starts, at the look before it as well as for the click. Once a command knows that nothing is there, it SHALL NOT ask again. `click --mark-tab` looks for the tab in front before it marks the title; when none is there, that look is the one that asks, and nothing is marked. The look for a tab that an earlier command opened in the background comes before the command and can ask for itself. `exec --mark-tab` in the daemon is several commands in this sense: each step, and the title that is put back at the end, can ask once. When there is no window, the error SHALL say so and name `safari-browser open <url>`. When the front window has no tab, the error SHALL say so and name the ways on: opening a page, or naming a tab. When a tab is there, or Safari does not answer that question within 2 seconds, the error SHALL be the one Safari gave. The time is not limited for a step that runs inside the daemon's `exec` request, where no script has a limit of its own. The command SHALL NOT run in another window, and SHALL NOT read or list the tabs of another window. Commands that treat this state in their own way are not part of this requirement, only these: `open` makes a new document when there is no window, `tabs` lists none, `close` says that there is nothing to close, and `tab <N>` says that there is no such tab. With `--profile` the window is one of that profile, about which the front window says nothing: the error SHALL NOT be this one, but the one that the command gave before, the one of Safari or that the target was not found.

#### Scenario: No tab in front

- **WHEN** a command that reads or acts on the page in front runs without a targeting flag and without `--profile`, and the front window has no tab or Safari has no window
- **THEN** the command fails and the error says which of the two it is and what to do
- **AND** nothing runs in another window

##### Example: what the error says

- **GIVEN** `js`, `get url`, `click a`, `reload` or `snapshot` without a targeting flag and without `--profile`, and Safari answers -1728

| Safari then says | The error |
| ---------------- | --------- |
| there is no window | names `safari-browser open <url>` |
| the front window has no tab | names `safari-browser open <url>`, `safari-browser documents --json`, `--url` and `--window-id` with `--tab-in-window` |
| the front window has 2 tabs | the one with -1728 |
| nothing in time | the one with -1728 |

##### Example: the two that drive a dialog

- **GIVEN** Safari without a window, or a front window without a tab
- **WHEN** user runs `pdf --allow-hid out.pdf` or `upload --native "input" file` without a targeting flag and without `--profile`
- **THEN** the error says which of the two it is, and nothing else was asked of Safari

##### Example: the file dialog without an answer

- **GIVEN** `upload --native "input" file` without a targeting flag and without `--profile`, no answer to how many tabs there are, and -1728 for the page in front
- **WHEN** the command fails
- **THEN** the error is the one with -1728, and the tabs of other windows were not listed

##### Example: a target that is named

- **GIVEN** a front window without a tab, and no tab whose address holds `nowhere`
- **WHEN** user runs `pdf --allow-hid out.pdf` or `upload --native "input" file` with `--url nowhere`, with or without `--profile Work`, or with `--profile Play`, which no window is of
- **THEN** the front window is not asked about, and the error says that the target was not found

##### Example: which page the file dialog is for

- **GIVEN** a front window with a page, and no window 99
- **WHEN** user runs `upload --native "input" file --window 99`
- **THEN** the error says that the target was not found, before anything is said about the clipboard or clicked
- **AND** without a targeting flag and without `--profile` both the look before the dialog and the click are for the page in front, and otherwise they are for the window that was found
- **AND** when that window goes away before the click, the error names that window, with `--window 1` too, and no page of another window is listed

##### Example: a window that has an id

- **GIVEN** a front window whose id is 71 and which has no tab
- **WHEN** user runs `get url`
- **THEN** its page is asked for by that id, the question about its tabs has a limit of 2 seconds, and the error says that the front window has no tab

##### Example: a click with a marker

- **GIVEN** `click a --mark-tab`, and a front window without a tab, or no window
- **WHEN** the tab to mark is looked for
- **THEN** the error says which of the two it is, it was asked once what is in front, and nothing was marked

#### Scenario: The file dialog for a profile

- **WHEN** user runs `upload --native` with `--profile` and no other targeting flag
- **THEN** the page is that of the first window of the profile, whatever is in front

##### Example: a page of another profile in front

- **GIVEN** a page of another profile in front, and windows 2 and 3 as the windows of the profile `Work`
- **WHEN** user runs `upload --native "input" file --profile Work`
- **THEN** the file field is clicked in window 2 and nowhere else, and window 2 is raised for the file dialog

### Requirement: Backward compatibility with existing scripts

The system SHALL NOT change behavior for invocations that omit all target flags, beyond switching the default read-only query from `current tab of front window` to `document 1`. In single-window Safari usage, `document 1` MUST be equivalent to `current tab of front window`, so existing scripts that assume the legacy target SHALL continue to work without modification. There are two exceptions; and `open` refuses `--new-tab` together with `--new-window`, with any number of windows (navigation). With several windows open, such an invocation is refused, and with any number it fails when Safari does not say which windows it has (see "Several windows need a target", #287). The other is a command that changes a page and runs after `open` or `tab new` put a page behind the one in front: it names no tab and fails, because it would act on the page of the person (non-interference, "What the person is looking at stays", #494). A command that only reads still runs there, but it reads the page in front and not the one that was opened, and says so on stderr. A person who sets a preferred profile asks for another change (capability `preferred-profile`, #554): a command without `--profile` then acts as if it had been given that one. When invocations supply `--url`, `--window`, `--tab`, or `--document`, the commands that act on a window SHALL use the native path resolver to map the target to a window. Those that use a dialog of Safari (`pdf`, and `upload` with `--native` or `--allow-hid`) SHALL then switch the tab when needed, raise that resolved window and use its dialog (`pdf` with keys, `upload` without, #101); `close` and `screenshot` SHALL act on it where it is.

#### Scenario: Single-window default targeting matches legacy

- **WHEN** Safari has exactly one window with one tab
- **AND** user runs `safari-browser get url` without any target flag
- **THEN** the returned URL MUST equal the URL of `current tab of front window`

#### Scenario: Commands with a dialog keep the front window when no flag is given

- **WHEN** user runs `safari-browser upload --native <input> <file>` without any target flag and one window is open
- **THEN** the file dialog is opened in the window that is in front when the command starts
- **AND** SHALL NOT be redirected to a non-focused document

#### Scenario: Commands with a dialog resolve the target when a flag is given

- **WHEN** user runs `safari-browser upload --native <input> <file> --url plaud` and Safari has a plaud window that is not the front window
- **THEN** the system SHALL resolve the plaud window
- **AND** SHALL raise that window (switching tab if the plaud document is in a background tab of that window)
- **AND** SHALL open the file dialog in that window, which is in front now

##### Example: close sends no keys

- **GIVEN** window 101 in front, and window 202 behind it
- **WHEN** `close` names the second tab of window 101 or the current tab of window 202
- **THEN** that tab is closed, and no script activates Safari, raises a window or changes a current tab
