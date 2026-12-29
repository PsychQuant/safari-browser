## MODIFIED Requirements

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
| `upload --native "input" f.txt --window 2` | nothing | the read that checks the target, the click and the dialog script name `window id 5822` |
| `screenshot --window 2 out.png` | nothing | the bounds and the title are read from `window id 5822` |
| `close --window 2`, when the id of window 2 cannot be read | nothing | one note; the close script names `window 2` |
| `close --window 1 --profile Work` (windows 2 and 3 belong to `Work`) | nothing | the windows are enumerated once in the whole command; the close script names `window id 5822` |

### Requirement: A tab resolved from a URL pattern is checked again when its content is read

When a command resolved a URL flag (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) to a tab whose window id is known, each later read of that tab through the bridge's JavaScript entry point or its read of the page's text or source (`get text` without a selector, `get source`) SHALL check first that the tab's URL still satisfies the pattern. For the first three flags the check is in the same AppleScript as the read; for `--url-regex` it is a script of its own just before it. The check and the read are separate Apple events, so a navigation that lands between them is not detected. A script that writes to the page through the same entry point (`tab unmark`, for one) is checked and made again in the same way, warnings included. What `tab unmark` writes comes from the title it read, so it SHALL write only in a tab that still has that title, whether its characters are composed or not. There are four exceptions: the page steps of `screenshot` (`--full`, `--element`) check the position of the tab, not its URL, as the screenshot specification says; the click of `upload --native` goes to the current tab of the window by its number (#353); the removal of the buffer of a failed `upload --js` goes to the place in which the last script of the upload ran, whatever address is there by then, as the file-upload specification says (the name of the buffer is its own, so nothing else is removed); and the title that an ephemeral marker replaced is put back in the page that was marked, which is told by what the marker left in it and not by its address, as the tab-ownership-marker specification says ("The marker stays with one tab").

When the check fails, or the tab or its window is gone, the pattern SHALL be looked up once more, within the profile the tab was resolved in, and the read SHALL be made again only in a tab of the same window. Otherwise the command SHALL fail and SHALL NOT print the other page's content.

With `--first-match`, a command that hands the flag to those reads SHALL apply it to that second lookup as well: when several tabs match by then, the first of them is taken, and when it is in the same window the read is made there. Once that read was answered and an empty text was not found to be a dialog's doing, a second warning on standard error names the tab; when the second lookup ends on a tab that changed again, the command fails and that warning SHALL NOT be printed. When a single tab matches by then, it is used without a warning. Two commands print no second warning: `save-pdf`, whose output has the address that was read, and `wait --js`. What a `wait` does when its tab leaves the URL is the matter of the `wait` specification, which says that the wait fails; `wait --js` does not do that yet when another tab matches (#475).

When a later read of a long element comes to a tab that has no such element, `get text` and `get html` SHALL fail with the error for an element that was not found. The later reads of one command (a text or HTML too long for one answer, the steps of `find`, the second read of `snapshot`, `js --large`) SHALL go to the tab the read before them was answered by, so that tab is looked up once and named once. What a read in parts stored is in the page of one tab: when that tab changes in the middle, the command fails. The element that `find` found is in the page of one tab as well: when a later step comes to another tab, or the page no longer has the element, the command SHALL fail and SHALL NOT click or fill anything, not an element that an earlier `find` left there either. When `js` sent its code to another tab than the one whose address it had read, that address SHALL NOT be used to tell a navigation. When the code itself took its tab away from the pattern, `js` SHALL report that navigation, whether no other tab, one or several match by then, and SHALL NOT name another tab: nothing ran there. It SHALL report a navigation only for code that is known to run: code that parses here in one of the two forms, or whose reply said that its result is ready to be read, or whose result had a length when it was asked for, which an empty result has too. For other code (it parses in neither form here, or is too long to be checked) the page can have left by itself at any moment, so `js` SHALL fail then, SHALL NOT say that the code navigated the page or ran, and SHALL NOT send it in its second form once it has seen, when it read the address after the first form, that the page changed. The check and the second form are separate steps: a page that leaves between them is not seen by that check, and the second form then goes to the page that came. With a URL flag the second form is a read like the others of this requirement: when the tab no longer matches, it is looked up once more in the same window, and the form goes to another tab there that matches. `js --large` reads its result in steps, so its tab can also be closed or moved in between. It SHALL compare the addresses of all tabs of the window from before the code was sent with those afterwards, and SHALL report a navigation only when the tab at its place shows another address, the tabs to its left show what they showed, and those to its right are all still there in their order; tabs that were opened meanwhile do not matter. It SHALL NOT report one when the address the tab had is on the right once more than before, because a new tab in front of it pushed it aside, or when its place shows the address the next tab had, because it was closed. A navigation to the address of the next tab, and one whose code opened a second tab at the old address on its right, look the same and are not reported either. Otherwise it SHALL fail, also when the code did navigate its tab and another tab was closed, moved or navigated meanwhile. This holds for every target, with and without a URL flag, but a command whose target is the current tab of a window fails before that when another tab has become the current one, as it does elsewhere. Safari has no id for a tab, so one case looks the same and is taken for a navigation: the tab is closed and a new one is opened in its place, as when the tab was the last one. When a new tab comes in front of a tab that navigates as well, the address that is reported is the one of the new tab. A navigation of that tab that somebody else made meanwhile is taken for one of the code. Without `--large`, and with it when Safari gave no id for the window of the target, only the address at the position of the tab is compared, so a tab that is closed right after the code ran can be taken for one that navigated. A step of `exec` that a daemon runs itself prints none of these warnings, as it does not print the first one; a step that `exec` runs as a command of its own prints what that command prints. `get text`, `get html`, `get value` and the element read of `save-image` hand the flag on. `save-image --with-cookies` SHALL NOT: with several other matches it fails as ambiguous. A single other match in the same window is still used there, and the cookie download then looks its target up for itself, so the two steps are not guaranteed to run in one tab.

#### Scenario: A resolved tab that navigates before get text reads it

- **WHEN** a URL flag matches one tab, and that tab navigates to a URL the pattern does not match after the resolution and before the read
- **THEN** `get text` fails with the target-changed error
- **AND** prints no text

##### Example: each URL flag

| Flag | Tab at resolution | Tab at the read | Result |
| ---- | ----------------- | --------------- | ------ |
| `--url w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-exact https://w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-endswith w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-regex w1\.example/2$` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |

#### Scenario: The tab leaves the pattern before its source is read

- **WHEN** a URL flag was resolved to a tab, and that tab navigates away from the pattern before `get source` reads it
- **THEN** the source of that other page is not printed

##### Example: the source of the named page

- **GIVEN** `get source --url a.example --first-match` with tabs 1 and 2 of one window, and tab 1 navigates elsewhere right after the first lookup

| Tab 2 shows | Result |
| ----------- | ------ |
| `https://a.example/2` | the source of tab 2 |
| `https://b.example/2` | target changed, and nothing is printed |

#### Scenario: The first match navigates away before the read

- **WHEN** `--url w1.example --first-match` was resolved to tab 1 of a window whose tabs 1, 2 and 3 match, and tab 1 navigates elsewhere before the read
- **THEN** the read is made in tab 2 of that window
- **AND** standard error names tab 2 in a second `--first-match` warning

##### Example: each command

| Command | First read goes to |
| ------- | ------------------ |
| `get text` | tab 2 |
| `get text "#sel"` | tab 2 |
| `get html "#sel"` | tab 2 |
| `save-image out --element svg` | tab 2 |

##### Example: get value

- **GIVEN** the same window, and tab 1 navigates elsewhere right after the first lookup
- **WHEN** `get value "#f" --url w1.example --first-match` runs
- **THEN** the value is read in tab 2, and standard error names tab 1 and then tab 2

##### Example: a long text

- **GIVEN** the same window, tab 2 holds a text too long for one answer, and tab 1 navigates elsewhere before the first read, or only before the text is read in parts
- **WHEN** `get text --url w1.example --first-match` runs
- **THEN** the whole text of tab 2 is printed, the tabs were listed twice, and standard error names tab 1 and then tab 2, each once

##### Example: tab unmark

- **GIVEN** tab 1 has a marked title and tab 2 has the title `second`, marked or not, and tab 1 navigates elsewhere after the first lookup
- **WHEN** `tab unmark --url w1.example --first-match` runs
- **THEN** the title of tab 2 is `second` without a marker, and no tab gets a title of another

##### Example: tab unmark, composed characters

- **GIVEN** a marked title with `が` and `é` as single characters, and a script that arrives in Safari with them decomposed
- **WHEN** `tab unmark` runs
- **THEN** the marker is gone and the title reads as before

##### Example: js --large, before the code is sent

- **GIVEN** tabs 1 and 2 match, and tab 1 leaves the pattern after `js --large '__reload()'` made the place for its result there
- **WHEN** the code runs in tab 2 and replaces the page at the same address
- **THEN** the command fails because the page was replaced, no navigation is reported, and tab 2 is named once

#### Scenario: The cookie download does not follow the first match

- **WHEN** `save-image --with-cookies` was resolved with `--first-match`, the tab navigates elsewhere before the read, and several other tabs match
- **THEN** the command fails as ambiguous and reads no tab

##### Example: several other matches

- **GIVEN** tabs 1, 2 and 3 of one window match `w1.example`, and tab 1 navigates elsewhere right after the first lookup
- **WHEN** `save-image out --element img --with-cookies --url w1.example --first-match` runs
- **THEN** it fails with the ambiguous-match error, and standard error names tab 1 only

#### Scenario: The code of js navigates its own tab

- **WHEN** `js` runs code in the tab `--url` found, and the code takes that tab to an address the pattern does not match
- **THEN** the command reports the navigation and the new address, and the exit code is 0

##### Example: with and without another match

- **GIVEN** `--url w1.example --first-match` found tab 1, and tab 2 matches as well, or no other tab does
- **WHEN** the code, with and without `--large`, takes tab 1 to `https://elsewhere.example/home`
- **THEN** the note names that address, and no warning names tab 2

##### Example: two more tabs that match

- **GIVEN** `js --large --url w1.example` found tab 1, the only one that matched
- **WHEN** two tabs that match are opened, and the code takes tab 1 to `https://elsewhere.example/home`
- **THEN** the note names that address, and the exit code is 0

##### Example: two more tabs that match, without --large

- **GIVEN** the same, and code that gives 300,000 characters
- **WHEN** `js` runs without `--large`, and the tabs change before the result is read back
- **THEN** the note names that address, and the exit code is 0

##### Example: a window without an id

- **GIVEN** `js --large` whose target is the front window by its position, because its id could not be read
- **WHEN** the address at that position is another one after the code ran
- **THEN** that counts as a navigation, as it does without `--large`

#### Scenario: Code that is not known to run

- **WHEN** `js` was given code that parses in neither form here, or that is too long to be checked, and the page goes to another address while the command runs
- **THEN** the command fails, and does not say that the code navigated the page

##### Example: at any moment, for any target

- **GIVEN** `js 'var ('`, with and without `--large`, and with no target, `--window 1`, `--url w1.example` or `--url w1.example/1`
- **WHEN** the page goes from `https://w1.example/1` to `https://w1.example/new` by itself after any one of the scripts that the command sends
- **THEN** the exit code is not 0, and standard error does not say that the code navigated the page

##### Example: after the second form

- **GIVEN** `js '1 +'`, for which neither form gives a reply
- **WHEN** the tab is found at another address after the second form
- **THEN** the command fails and says that it is not known whether the code ran, and the code was sent twice, once in each form

##### Example: code that is too long to be checked

| `js` with more than 1,000,000 characters; the result is 300,000 characters, or with `--large` also empty or one newline | The page leaves | Result |
| --- | --- | --- |
| `--large` | right after the code was sent, to an address `--url` does not match | fails, no navigation is reported |
| `--large` | after the length of the result was read, to an address that `--url` matches, or not | the navigation is reported, exit code 0 |
| without `--large` | after the reply said that the result is ready to be read, to either | the navigation is reported, exit code 0 |

#### Scenario: The tab of js --large goes away while its result is read

- **WHEN** the tab in which `js --large` ran its code is closed or moved before the result was read
- **THEN** the command does not say that the code navigated the page, and fails unless the tab is found again where it moved to

##### Example: closed and moved

- **GIVEN** `js --large --url w1.example --first-match` stored a result of 300,000 characters in tab 1, and tab 2 matches as well, or not
- **WHEN** tab 1 is closed, or moved behind the others, before the first part is read
- **THEN** standard error names no address the code went to, and the exit code is 0 only for the moved tab when no other one matches

##### Example: what the tabs show

- **GIVEN** a window with the tabs 1, 2 and 3, and code that ran in tab 2

| Meanwhile | A navigation is reported |
| --- | --- |
| tab 2 went to another address, with or without a new tab next to it or at the end | yes |
| tab 2 went to another address, and tab 1 or tab 3 did so too, or tab 3 was closed | no |
| tab 2 was closed, with or without a new tab at the end | no |
| tab 2 was closed, a new tab came at the end, and the tab now at 2 went to another address | no |
| tab 2 was moved to the end | no |
| a new tab came in front of tab 2 | no |
| tab 2 was closed, and a new tab with the address of tab 3 came at the end | no |
| tab 2 went to the address of tab 3 | no |
| (the code ran in tab 3) tab 3 was closed and a new tab came in its place | yes |

#### Scenario: The tab goes away between two steps of find

- **WHEN** `find` with `--first-match` found an element in tab 1, tab 1 leaves the pattern before the click or the fill, and tab 2 matches
- **THEN** the command fails and nothing is clicked or filled in either tab

##### Example: click and fill

- **GIVEN** an earlier `find` left another element in tab 2
- **WHEN** `find role x click` or `find role x fill hello` comes to tab 2 for its last step
- **THEN** that element gets no click and no value, and the exit code is not 0

#### Scenario: The second choice navigates away too

- **WHEN** the tab the second lookup picked navigates elsewhere before it is read
- **THEN** the command fails with the target-changed error
- **AND** standard error holds only the first `--first-match` warning

##### Example: get text and get value

- **GIVEN** tabs 1, 2 and 3 of one window match `w1.example`, tab 1 navigates elsewhere after the first lookup and tab 2 after the second
- **WHEN** `get text --url w1.example --first-match` or `get value "#f" --url w1.example --first-match` runs
- **THEN** it fails with the target-changed error, two lookups were made, and one warning was printed

#### Scenario: A tab that navigates during upload --js

- **WHEN** the tab of `upload --js --url w1.example/2` navigates to a URL the pattern does not match while the file is being transferred, and no other tab matches
- **THEN** the command fails and puts nothing into the file input

##### Example: the tab leaves the pattern

- **GIVEN** the tab navigates right after the page side of the transfer was prepared
- **WHEN** the next step looks the pattern up
- **THEN** the command fails with the document-not-found error, and no script that sets the input's files is sent
