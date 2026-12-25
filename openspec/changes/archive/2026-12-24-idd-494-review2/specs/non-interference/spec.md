## MODIFIED Requirements

### Requirement: What the person is looking at stays

Unless a flag in the table of "Explicit opt-in for interfering operations" asks for it, a command SHALL NOT activate Safari, SHALL NOT raise a window, and SHALL NOT put another tab in place of the current one of Safari's front window. This comes before `human-emulation` where the two disagree (#494).

Three commands change what the front window shows because that is all they are for, and this is a closed list: `tab <N>` for that window, `tab focus` with a target in that window, and `close` for its current tab. They still SHALL NOT activate Safari or raise a window. `open --replace-tab`, `open` with a flag that names the current tab of that window, and every command that acts on that tab without a target change its page, not which tab is shown.

A new tab SHALL be made behind the current one. `open` SHALL find a tab that shows the page already: in a window that is not the front one it SHALL be made the current tab there, and the window SHALL stay where it is; in the front window nothing SHALL be switched. For a new window Safari gives no way to make it behind the others; the window that was in front SHALL be put back in front after it. Which window a person sees besides the front one, on another display for example, is not known, and does not count.

`open` and `tab new` SHALL print the flags that name the tab, `--window-id <id> --tab-in-window <n>`, as the one line of stdout, and nothing else there, also with `--foreground` and for a window opened through Safari's menu; what happened is said on stderr. The place SHALL be asked of the tab that was made, not of the current tab, which is the person's. `open` prints nothing on stdout when a flag named the tab that it navigated. A line on stderr that names `--foreground` SHALL say that an agent should ask the person first.

A command that names no tab acts on the current tab of the front window, or of the first window of the profile when only `--profile` is given. After `open` or `tab new` put a page behind it, that is the page of the person. So those two commands SHALL leave a note of the tab in a file of the user, with the window id, the position and the time, and nothing about the page; a later one in the same window replaces it. Notes that two commands write at the same moment SHALL both be kept, and when a note cannot be written `open` and `tab new` SHALL say so on stderr, because later commands are then not stopped. While such a note is less than 30 minutes old:

- a command that changes a page SHALL fail before it sends anything to the page, when it names no tab, unless Safari says that the current tab it would act on is the one that was opened last. No answer from Safari is not such a statement. The error SHALL name the flags of that tab, or say that it was closed, and say that `--window 1` means the tab in front. A step of `exec` that is stopped in the daemon SHALL have this text as its message, and the code `tabNotNamed`;
- a command that only reads SHALL go on, and say on stderr which tab it reads and the flags of the noted one.

`--profile` alone names no tab. With it, only a tab that was opened in a window of that profile counts. `--foreground`, and `tab <N>` without a target and without `--profile`, SHALL drop the notes: they chose what the front window shows. A page that `--foreground` found in the front window of another Space is not in front, and is noted. After `close`, the note of that window SHALL name the place that its tab has now, or say that the tab was closed. Whether the noted tab is still there is not asked: a person who closed it has the tab in front to themselves all the same. Without a note Safari SHALL NOT be asked anything. The 30 minutes are a choice: a run that opens a page and goes on with it is over by then, or names its tab. A person who moves tabs in between can make a note point at another tab; then a command is stopped once too often, or goes on when the tab that the person moved to that place is shown.

The commands that change a page are a closed list: `back`, `forward`, `reload`, `close`, `click`, `dblclick`, `check`, `uncheck`, `drag`, `hover`, `focus`, `mouse`, `press`, `fill`, `type`, `select`, `find`, `scroll`, `scrollintoview`, `highlight`, `set`, `js`, `wait --js`, `open --replace-tab`, `upload`, `cookies set`, `cookies clear`, `storage` with `set`, `remove` or `clear`, `console` and `errors` with `--start` or `--clear`, and `tab unmark`. The others that take a target only read. `js` and `wait --js` are in the list because their code may do anything. For `exec` the rule holds for each step, and with `--mark-tab` for the whole run before the marker is written, because the marker changes the title.

#### Scenario: A page is opened behind what the person is looking at

- **WHEN** `open` or `tab new` runs without `--foreground`
- **THEN** no script activates Safari, raises a window or changes the current tab of the front window

##### Example: every way to open one

- **GIVEN** window 101 in front with its first tab shown, and window 202 behind it
- **WHEN** `open` runs with a new address alone, with `--new-tab`, with `--profile`, with `--window-id 202`, or with `--url`, and `tab new` with and without `--window-id 202`
- **THEN** no script contains `activate`, `set index` or `set current tab`
- **AND** where a tab was made, stdout is one line such as `--window-id 101 --tab-in-window 3`

##### Example: the place that is printed

- **GIVEN** the script of a new tab in window 202, in the front window, or in window 2
- **WHEN** it has made the tab
- **THEN** it reads the index of that tab, not of the current one, and returns it with the id of the window

##### Example: a new window

- **GIVEN** window 101 in front
- **WHEN** `open <url> --new-window` runs
- **THEN** the script reads the id of the front window, makes the new one, and puts the first one back in front

##### Example: open in another window

- **GIVEN** the second tab of window 202 shows the page, and window 101 is in front
- **WHEN** `open <page>` runs
- **THEN** that tab becomes the current one of window 202, and window 202 is not raised

#### Scenario: Only what a flag asks for can bring Safari forward

- **WHEN** a script of this program can activate Safari, raise a window or change a current tab
- **THEN** its place in the source is on a list that a test compares with the source

##### Example: the places in the source

- **GIVEN** the four files that have such scripts and how many each has
- **WHEN** another one is written anywhere in `Sources`
- **THEN** the test fails until it is added to the list with its reason

##### Example: an agent reads it in the help

- **GIVEN** `open`, `tab`, `tab focus` and `upload`
- **WHEN** their help is printed
- **THEN** the text of `--foreground`, or `--native` for `upload`, says that an agent should ask the person first

##### Example: a hint names the flag

- **GIVEN** a new address, a page in another tab of the front window, and one in a window behind it
- **WHEN** `open` runs for each without `--foreground`
- **THEN** stderr names `--foreground` and says that an agent should ask the person first

#### Scenario: A command that names no tab after a page was opened behind

- **WHEN** a command names no tab, and a page was opened in the background less than 30 minutes ago
- **THEN** one that changes the page fails and names the flags of that tab, and one that reads says which tab it reads

##### Example: one that changes the page

- **GIVEN** `open <url>` made tab 3 of window 101, whose first tab is shown
- **WHEN** a command of the closed list runs without a target, or with `--profile` alone, `open <other> --replace-tab` and `wait --js` included
- **THEN** it fails with `--window-id 101 --tab-in-window 3` and `--window 1` in its error, and no JavaScript is run

##### Example: one that names it

- **GIVEN** the same tab
- **WHEN** `reload` runs with `--window-id 101 --tab-in-window 2`, with `--window 1`, or with `--url`
- **THEN** it runs

##### Example: one that reads

- **GIVEN** the same tab
- **WHEN** `get url` runs without a target
- **THEN** it prints the address of the first tab, and stderr names the flags of the third

##### Example: when it does not count

- **GIVEN** no note, a note of half an hour ago, a noted tab that is the current one, one of another profile than `--profile`, or a later `--foreground` or `tab 2`
- **WHEN** `reload` runs without another target
- **THEN** it runs

##### Example: what does not let it go on

- **GIVEN** `open <url>` made or found tab 3 of window 101, whose first tab is shown

| Before `reload` without a target | It fails and names |
| -------------------------------- | ------------------ |
| Safari does not say which tab is in front | tab 3 |
| the page in front was itself used by an earlier `open` | tab 3 |
| `tab 1 --profile Work`, for another window | tab 3 |
| `close` of tab 2, whichever tab is shown after it | tab 2, its place now |
| `close` of tab 3, whichever tab is shown after it | no tab: it was closed |

##### Example: two that open at once

- **GIVEN** 40 commands that each open a page in a window of its own
- **WHEN** they write their notes at the same moment
- **THEN** all 40 notes are there

##### Example: the note cannot be written

- **GIVEN** a folder in which the note cannot be written
- **WHEN** `open <url>` runs
- **THEN** it ends without an error, prints the flags, and says on stderr that later commands are not stopped

##### Example: the steps of exec

- **GIVEN** the steps `click`, `js`, `press`, `storage local set get b`, `storage local remove get`, `storage local get set`, `get url`, `get text` and `documents`, without a target
- **WHEN** they run in the daemon after that `open`
- **THEN** the first five fail with the flags of the tab in their message and no JavaScript is run, the next three run and say which tab they read, and `documents` runs
- **AND** with `--mark-tab-persist` the run fails before a title is changed

### Requirement: Daemon mode does not lower the default non-interference guarantees

Enabling daemon mode MUST NOT cause any individual command to perform a more interfering action than the same command would perform in stateless mode. Specifically, daemon mode MUST NOT: cache stale window state that causes the daemon to raise a window the user has since backgrounded, skip the spatial-gradient layering defined in the `human-emulation` capability, or perform any pre-emptive tab activation in the absence of an explicit command.

#### Scenario: Daemon respects Layer 1 noop

- **WHEN** daemon mode is enabled and a command without `--foreground` targets the tab that is already the front tab of the front window
- **THEN** the daemon performs the same noop as the stateless path — no `activate window` AppleScript is issued

##### Example: steps on the tab in front

- **GIVEN** the first tab of window 101 is the current one of the front window
- **WHEN** `get url`, `js`, `click` and `documents` run as steps in the daemon, without a target, with `--window 1`, with `--window-id 101`, and with `--url`
- **THEN** no script contains `activate`, `set index` or `set current tab`
