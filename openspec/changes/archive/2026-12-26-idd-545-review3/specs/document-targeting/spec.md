## MODIFIED Requirements

### Requirement: No tab in front

When a command without a targeting flag and without `--profile` asks Safari for the page in front and Safari answers that it could not find it (the error numbers -1719 and -1728, and -10006 for `open --replace-tab`, which sets the page), the system SHALL ask how many windows there are and how many tabs the front window has. `pdf` and the file dialog of `upload` SHALL ask this before they announce or do anything. The file dialog of `upload` without a targeting flag and without `--profile` is for the page in front, at the look before it as well as for the click. Once a command knows that nothing is there, it SHALL NOT ask again. `click --mark-tab` looks for the tab in front before it marks the title; when none is there, that look is the one that asks, and nothing is marked. The look for a tab that an earlier command opened in the background comes before the command and can ask for itself. `exec --mark-tab` in the daemon is several commands in this sense: each step, and the title that is put back at the end, can ask once. When there is no window, the error SHALL say so and name `safari-browser open <url>`. When the front window has no tab, the error SHALL say so and name the ways on: opening a page, or naming a tab. When a tab is there, or Safari does not answer that question within 2 seconds, the error SHALL be the one Safari gave. The time is not limited for a step that runs inside the daemon's `exec` request, where no script has a limit of its own. The command SHALL NOT run in another window, and SHALL NOT read or list the tabs of another window. Commands that treat this state in their own way are not part of this requirement, only these: `open` makes a new document when there is no window, `tabs` lists none, `close` says that there is nothing to close, and `tab <N>` says that there is no such tab. With `--profile` the window is one of that profile, about which the front window says nothing: the error SHALL NOT be this one, but the one that the command gave before, the one of Safari or that the target was not found.

#### Scenario: No tab in front

- **WHEN** a command that reads or acts on the page in front runs without a targeting flag, and the front window has no tab or Safari has no window
- **THEN** the command fails and the error says which of the two it is and what to do
- **AND** nothing runs in another window

##### Example: what the error says

- **GIVEN** `js`, `get url`, `click a`, `reload` or `snapshot` without a targeting flag, and Safari answers -1728

| Safari then says | The error |
| ---------------- | --------- |
| there is no window | names `safari-browser open <url>` |
| the front window has no tab | names `safari-browser open <url>`, `safari-browser documents --json`, `--url` and `--window-id` with `--tab-in-window` |
| the front window has 2 tabs | the one with -1728 |
| nothing in time | the one with -1728 |

##### Example: the two that drive a dialog

- **GIVEN** Safari without a window, or a front window without a tab
- **WHEN** user runs `pdf --allow-hid out.pdf` or `upload --native "input" file` without a targeting flag
- **THEN** the error says which of the two it is, and nothing else was asked of Safari

##### Example: the file dialog without an answer

- **GIVEN** `upload --native "input" file` without a targeting flag, no answer to how many tabs there are, and -1728 for the page in front
- **WHEN** the command fails
- **THEN** the error is the one with -1728, and the tabs of other windows were not listed

##### Example: a target that is named

- **GIVEN** a front window without a tab, and no tab whose address holds `nowhere`
- **WHEN** user runs `pdf --allow-hid out.pdf` or `upload --native "input" file` with `--url nowhere`, with or without `--profile Work`, or with `--profile Play`, which no window is of
- **THEN** the front window is not asked about, and the error says that the target was not found

##### Example: which page the file dialog is for

- **GIVEN** a front window with a page, and no window 99
- **WHEN** user runs `upload --native "input" file --window 99`
- **THEN** the error says that the target was not found, before anything is said about the keyboard or clicked
- **AND** without a targeting flag and without `--profile` both the look before the dialog and the click are for the page in front, and otherwise they are for the window that was found
- **AND** when that page goes away before the click, and Safari does not answer how many tabs there are, the error is the one Safari gave without a target, and no window is listed; with `--window 1` it says that the target was not found

##### Example: a window that has an id

- **GIVEN** a front window whose id is 71 and which has no tab
- **WHEN** user runs `get url`
- **THEN** its page is asked for by that id, the question about its tabs has a limit of 2 seconds, and the error says that the front window has no tab

##### Example: a click with a marker

- **GIVEN** `click a --mark-tab`, and a front window without a tab, or no window
- **WHEN** the tab to mark is looked for
- **THEN** the error says which of the two it is, it was asked once what is in front, and nothing was marked

### Requirement: Window number resolved to its id at command start

The commands in the closed list below SHALL resolve `--window <n>`, and `--window <n> --tab-in-window <m>`, to the stable id of the window that is the `n`-th window when the command starts, once, after the command's own argument checks and before any other Apple event of the command, and SHALL then address that window as `--window-id <id>` addresses it (see "Target a window by its stable id"): without `--tab-in-window`, the current tab of that window at each Apple event; with `--tab-in-window <m>`, `tab <m> of window id <id>`, where `<m>` stays a position inside that window at each Apple event (#188). No AppleScript sent after the id was read SHALL address the target window by its position; an enumeration that lists every window is not addressing the target. `--window <n>` keeps its meaning: `n` counts windows from the front, and with `--profile <name>` it counts only that profile's windows, at the moment the command starts. Seven argument checks SHALL be made before the pin, and so before Safari is contacted; the list is closed, and only these seven are moved or kept in front of it: (1) a `scroll` direction; (2) a `set media` scheme; (3) a `press` with no key name; (4) a `find` locator; (5) an `exec` script whose `--script` file does not exist, or that does not parse or exceeds `--max-steps`; (6) `upload`'s check that the file exists; (7) `upload`'s 10 MB limit, when it takes its JavaScript path by default (with `--js` that limit is checked at parse time). The daemon's validation of a script-run request (its envelope, its script, and whether a step's command and arguments are ones it runs in-process) also comes before the attempt the daemon makes; it belongs to script-exec and is not part of this list. `find` still makes its action check ("Action must be click or fill") and its text check ("fill action requires text argument") after its lookup has run in Safari, as it did before this requirement, which does not cover them. Checks made by ArgumentParser's `validate()` run at parse time and are not part of this rule.

Without `--profile`, the id SHALL be read with one query that names window `n` (with `--tab-in-window <m>`, the same query SHALL also read the window's tab count, and the id SHALL be used only when `1 <= m <= tab count`); the query SHALL NOT probe for dialogs. With `--profile`, the id SHALL be the one a single profile-scoped enumeration reads for that window (for `--tab-in-window <m>`, the enumeration's tab `m` of that window), without a dialog probe; that enumeration SHALL be the profile check for the whole command, and later Apple events of the command SHALL NOT enumerate again to check the id against the profile (a window's profile does not change while it is open). Only a check made by the process that sends the Apple events SHALL count as that check. The private record of `<n>` that `exec` hands to each step with `--window-id <id>` words a miss; it SHALL NOT be taken as proof that the id belongs to the profile, whether it arrives in a command's arguments or in a request to the daemon. An id that arrives with that record under `--profile` SHALL be checked against the profile by its receiver before anything is read from or written to that window: once, when the command starts, by a command in the closed list below; once per request, by the daemon when it runs a script, and before the tab-ownership marker reads the title when the request carries one; and, by a command outside the list, exactly as a `--window-id <id>` the user typed is checked.

When the id cannot be read — no `n`-th window, a window with no tab, a tab `m` outside the window, an enumeration record without a window id, or, without `--profile`, a query that does not answer — the command SHALL keep the positional target, so that its first step fails, or runs, exactly as it did before this requirement, and SHALL write one note to stderr saying that `--window <n>` is looked up by its position at each step. `exec` is the one exception to the note: when its script is handed to the daemon, `exec` SHALL NOT write the note for its own failed read, because the daemon makes one more attempt (see script-exec, "Shared target resolution"); the note is then written only if that attempt fails too. Under `--profile`, an enumeration that times out or fails SHALL be reported as the command's error, not retried by the first step; for `exec` that command is `exec` itself, so no step runs and no per-step result is printed (see script-exec, "Shared target resolution"). `tab is-marked` and `tab unmark` SHALL report it with the exit status they give any other error, 2, and never with 1, which `tab is-marked` gives for a tab that carries no marker; the same holds for an id of another profile refused at command start. A cancelled command SHALL stop instead.

When the window whose id was read closes before a later step, or the tab `m` of it is gone, that step SHALL fail with a document-not-found error and SHALL NOT act on the window now in position `n`, on the front window, or on any other window. The error's pattern SHALL begin with `window <n> (window id <id> at command start)` (with `--tab-in-window`, `window <n> tab <m> (window id <id> at command start)`); it SHALL end with ` (profile: "<name>")` in two cases only, a closed list: (1) the check against `--profile` of an id at command start fails, because the id is not one of that profile's windows (this is what an `exec` step, or the daemon, reports for an id of another profile), and (2) a `js`, `wait` or `save-pdf` step under `--profile` cannot read the window's current tab. A pinned window that closes after the pin SHALL NOT get the suffix. The error's listing and hint SHALL be those of item 8 of "Document not found surfaces discoverable error". `js`, `wait` and `save-pdf` steps of an `exec` run that receive the resolved id SHALL name `<n>` the same way. Commands that resolve `--profile` once and pass no profile to their later calls (`get text`, `get html`, `save-image`, `upload` on its JavaScript path, `open`) list, for a window that is gone, the note of a window that is gone, not the profile's tabs.

The commands are a closed list: `back`, `check`, `uncheck`, `click`, `console`, `cookies get`, `cookies set`, `cookies clear`, `dblclick`, `drag`, `errors`, `fill`, `find`, `focus`, `forward`, every `get` subcommand, `highlight`, `hover`, every `is` subcommand, every `mouse` subcommand, `open` when it navigates (not `--new-tab` or `--new-window`), `press`, `reload`, `save-image`, `scroll`, `scrollintoview`, `select`, `set media`, `snapshot`, every `storage` subcommand, `tab is-marked`, `tab unmark`, `type`, `upload` on its JavaScript path (`--js`, or neither `--native` nor `--allow-hid`), and `exec` (only when some step, or the tab-ownership marker, uses the exec-level target). The exceptions are also a closed list, each for its own reason: `js`, `wait` and `save-pdf` already resolve `--window <n>` once at command start and additionally require the current tab not to change; `tabs`, `tab focus`, `tab new` and `open --new-tab` read the window's id themselves before acting, and `exec` runs none of them (nor `tab <n>`, `open` or `close`) as a step, so none of them receives the id `exec` read (script-exec, Phase 1 command coverage; safari-browser#377); `tab <n>` with `--window <n>` and no `--profile` switches the tab in a single Apple event that names the window by its position (with `--profile` it uses the id the profile-scoped enumeration read); `pdf-cache get` reads one tab URL through a seam its tests inject, and nothing after it addresses the window; `close`, `screenshot`, `pdf`, and `upload` on its native paths are out of scope (safari-browser#353); `open --new-window`, `documents` and `wait <ms>` read or act on no existing tab; and a command given no targeting flag keeps the front window, looked up at each Apple event (safari-browser#287), except `open --replace-tab`, which reads the id of the front window once (navigation, "Open URL in current tab"). A command added later that composes the shared targeting options SHALL resolve `--window <n>` this way or be added to this list of exceptions.

`click --mark-tab` (and `--mark-tab-persist`) SHALL resolve the id before it reads and rewrites the title, so the wrap, the click and the unwrap address the same window by id. Five rules of this requirement do not hold for it, a closed list, because its click goes to the tab that was marked (tab-ownership-marker, "The click goes to the marked tab"): (1) `<m>` is a position only until the tab is marked, and the click follows the tab when it moves in its window; (2) the current tab is settled before the mark, and the click goes to it also when another tab is the current one by then; (3) when the tab or its window is gone, the error is that of a target that changed, not a document-not-found error; (4) without `--window`, the id of the window is read before the mark too, for a command without a target as for `--profile` or `--window-id`; (5) when the id cannot be read, the command does not go on with the position: nothing is marked and nothing is clicked (tab-ownership-marker, "Ephemeral marker default"), and the note about the position is written as for any command. The tab-ownership marker of `exec` settles its tab in the same way.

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
