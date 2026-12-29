## MODIFIED Requirements

### Requirement: What the person is looking at stays

Unless a flag in the table of "Explicit opt-in for interfering operations" asks for it, a command SHALL NOT activate Safari, SHALL NOT raise a window, and SHALL NOT put another tab in place of the current one of Safari's front window. This comes before `human-emulation` where the two disagree (#494).

Three commands change what the front window shows because that is all they are for, and this is a closed list: `tab <N>` for that window, `tab focus` with a target in that window, and `close` for its current tab. They still SHALL NOT activate Safari or raise a window. `open --replace-tab`, `open` with a flag that names the current tab of that window, and every command that acts on that tab without a target change its page, not which tab is shown.

A new tab SHALL be made behind the current one. `open` SHALL find a tab that shows the page already: in a window that is not the front one it SHALL be made the current tab there, and the window SHALL stay where it is; in the front window nothing SHALL be switched. For a new window Safari gives no way to make it behind the others; the window that was in front SHALL be put back in front after it. When Safari gives that window no id, it cannot be named and is not put back, and stderr SHALL say that the new window is in front of it. Then, and when Safari had no window before, the new page is the one in front in Safari: stderr SHALL say that, and SHALL NOT call it a page in the background nor advise `--foreground` (#542). Which window a person sees besides the front one, on another display for example, is not known, and does not count.

`open` and `tab new` SHALL print the flags that name the tab, `--window-id <id> --tab-in-window <n>`, as the one line of stdout, and nothing else there, also with `--foreground` and for a window opened through Safari's menu; what happened is said on stderr. The place SHALL be asked of the tab that was made, not of the current tab, which is the person's. `open` prints nothing on stdout when a flag named the tab that it navigated, nor with `--replace-tab`, which names the current one. When Safari gives a new window no id, `open --new-window` prints nothing there and SHALL say on stderr that it is not known which tab it is and that later commands are not stopped because of it. A page that was noted before stays noted, unless `--foreground` was given. A new tab in a window that has no id SHALL fail before it is made: nothing could name it.

A text of the CLI that advises one of these SHALL say that an agent should ask the person first. This is a closed list: `--foreground`, `--native` of `upload`, `--allow-hid` of `upload`, `pdf` and `open`, `tab focus`, and `tab <N>`. It is about help, errors, warnings and notes; a text that only says that such a flag was not given, or which flags exclude each other, advises nothing.

A command that names no tab acts on the current tab of the front window, or of the first window of the profile when only `--profile` is given. After `open` or `tab new` put a page behind it, that is the page of the person. So those two commands SHALL leave a note of the tab in a file of the user, with the window id, the position and the time, and nothing about the page; a later one in the same window replaces it. An `open` that navigated a tab that a flag named leaves none: whoever ran it has named the tab and can name it again. Notes that two commands write at the same moment SHALL both be kept, and when a note cannot be written `open` and `tab new` SHALL say so on stderr, because later commands are then not stopped. While such a note is less than 30 minutes old:

- a command that changes a page SHALL fail before it sends anything to the page, when it names no tab, unless Safari says that the current tab it would act on is the one that was opened last. No answer from Safari is not such a statement. When Safari says that it has no window, or that the front one (with `--profile`, the first one of the profile) has no tab, the command SHALL go on, without the line for a command that reads: there is no page of anyone, `open --replace-tab` makes a window, and the others say what is missing. The error SHALL name the flags of that tab, or say that it was closed, and say that `--window 1` means the tab in front. A step of `exec` that is stopped in the daemon SHALL have this text as its message, and the code `tabNotNamed`;
- a command that only reads SHALL go on, and say on stderr which tab it reads and the flags of the noted one.

`--profile` alone names no tab. With it, only a tab that was opened in a window of that profile counts. `--foreground`, and `tab <N>` without a target and without `--profile`, chose what the front window shows, and so did `open --new-window --profile <name> --allow-hid`, whose window Safari puts in front. After one of them the note of that window SHALL be dropped, and the notes of the other windows SHALL count for a command with `--profile` only: in those windows nothing was chosen. When the id of the front window is not known, no note is dropped, and all of them count with `--profile` only. A page that `--foreground` found in the front window of another Space is not in front, and is noted. After `close`, the note of that window SHALL name the place that its tab has now, or say that the tab was closed. Whether the noted tab is still there is not asked: a person who closed it has the tab in front to themselves all the same. Without a note Safari SHALL NOT be asked anything. The 30 minutes are a choice: a run that opens a page and goes on with it is over by then, or names its tab. A person who moves tabs in between can make a note point at another tab; then a command is stopped once too often, or goes on when the tab that the person moved to that place is shown.

The commands that change a page are a closed list: `back`, `forward`, `reload`, `close`, `click`, `dblclick`, `check`, `uncheck`, `drag`, `hover`, `focus`, `mouse`, `press`, `fill`, `type`, `select`, `find`, `scroll`, `scrollintoview`, `highlight`, `set`, `js`, `wait --js`, `open --replace-tab`, `screenshot --full`, `upload`, `cookies set`, `cookies clear`, `storage` with `set`, `remove` or `clear`, `console` and `errors` with `--start` or `--clear`, and `tab unmark`. The others that take a target only read. `js` and `wait --js` are in the list because their code may do anything, and `screenshot --full` because it scrolls the page and changes the size of its window for a moment. `dialog dismiss` takes no target of this kind and SHALL NOT be stopped: it presses the button that the caller names, in a dialog that keeps the page from being used. For `exec` the rule holds for each step, and with `--mark-tab` for the whole run before the marker is written, because the marker changes the title.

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
- **AND** it answers with the window that was not there before, wherever Safari lists it

##### Example: the window in front has no id

- **GIVEN** a Safari that answers `missing value` for the id of the window in front
- **WHEN** `open <url> --new-window` makes window 300
- **THEN** stdout is `--window-id 300 --tab-in-window 1`, and stderr says that the new window is in front of the other one

##### Example: the new page is the one in front

- **GIVEN** a Safari without a window, or one that answers `missing value` for the id of the window in front
- **WHEN** `open <url>`, `tab new` or `open <url> --new-window` makes window 300 in the first, or `open <url> --new-window` in the second
- **THEN** stdout is `--window-id 300 --tab-in-window 1`, and stderr says that the page is the one in front in Safari, without `in the background` and without `--foreground`
- **AND** the tab is noted, because the person can go to another page before the next command

##### Example: a window without an id

- **GIVEN** a Safari that answers `missing value` for the id of a window
- **WHEN** `open <url> --new-window` makes that window, or `open <url>` or `tab new` would make a tab in it
- **THEN** the first ends without an error, prints nothing on stdout, and says on stderr that later commands are not stopped because of this page; the others fail and no tab is made

##### Example: open in another window

- **GIVEN** the second tab of window 202 shows the page, and window 101 is in front
- **WHEN** `open <page>` runs
- **THEN** that tab becomes the current one of window 202, and window 202 is not raised

#### Scenario: Only what a flag asks for can bring Safari forward

- **WHEN** a script of this program can activate Safari, raise a window or change a current tab
- **THEN** its place in the source is on a list that a test compares with the source

##### Example: the places in the source

- **GIVEN** the files that have such scripts, or hand on whether something is shown, and how many each has
- **WHEN** another one is written anywhere in `Sources`
- **THEN** the test fails until it is added to the list with its reason

##### Example: an agent reads it in the help

- **GIVEN** `open`, `tab`, `tab focus`, `upload` and `pdf`
- **WHEN** their help is printed
- **THEN** the entry of each of `--foreground`, `--native` and `--allow-hid` says that an agent should ask the person first

##### Example: a hint names the flag

- **GIVEN** a new address, a page in another tab of the front window, and one in a window behind it
- **WHEN** `open` runs for each without `--foreground`
- **THEN** stderr names `--foreground` and says that an agent should ask the person first

##### Example: other hints

- **GIVEN** `open --new-window --profile Work` without `--allow-hid`, `pdf` without it, a file of 11 MB for `upload`, a script that ran out of time in a background tab, one that read no text there, a screenshot of a background tab, and one whose crop failed
- **WHEN** the error or the warning is printed
- **THEN** it names the flag or the command that it advises, and says that an agent should ask the person first

#### Scenario: A command that names no tab after a page was opened behind

- **WHEN** a command names no tab, and a page was opened in the background less than 30 minutes ago
- **THEN** one that changes the page fails and names the flags of that tab, and one that reads says which tab it reads

##### Example: one that changes the page

- **GIVEN** `open <url>` made tab 3 of window 101, whose first tab is shown
- **WHEN** a command of the closed list runs without a target, or with `--profile` alone, `open <other> --replace-tab` and `wait --js` included
- **THEN** it fails with `--window-id 101 --tab-in-window 3` and `--window 1` in its error, and no JavaScript is run
- **AND** `screenshot --full` fails so too, and `screenshot` alone does not

##### Example: one that names it

- **GIVEN** the same tab
- **WHEN** `reload` runs with `--window-id 101 --tab-in-window 2`, with `--window 1`, or with `--url`
- **THEN** it runs

##### Example: one that reads

- **GIVEN** the same tab
- **WHEN** `get url` runs without a target
- **THEN** it prints the address of the first tab, and stderr names the flags of the third

##### Example: when it does not count

- **GIVEN** no note, a note of half an hour ago, a noted tab that is the current one, one of another profile than `--profile`, or a later `--foreground` of `open`, `tab focus` or `tab 2`, or `tab 2` without it, also when the page was opened in another window
- **WHEN** `reload` runs without another target
- **THEN** it runs

##### Example: no window is open any more

- **GIVEN** `open <url>` put a page behind the one in front, and then every window was closed
- **WHEN** `reload`, `get url` and `open <url> --replace-tab` run without a target
- **THEN** the first two say that Safari has no window, and the third makes one
- **AND** with `--profile Work`, when the first window of that profile has no tab, `reload` is not stopped because of the page

##### Example: what does not let it go on

- **GIVEN** `open <url>` made or found tab 3 of window 101, whose first tab is shown

| Before `reload` without a target | It fails and names |
| -------------------------------- | ------------------ |
| Safari does not say which tab is in front | tab 3 |
| the page in front was itself used by an earlier `open` | tab 3 |
| `tab 1 --profile Work`, for another window | tab 3 |
| `open` found the page in tab 1 of window 202, and tab 1 of window 101 is shown | tab 1 of window 202 |
| `open --foreground --profile` found the page in tab 2 of window 101, which is in another Space | tab 2 of window 101 |
| the page was opened in window 202 of the profile Work, then `tab 2`, or `open --foreground` in window 101; `reload --profile Work` | tab 2 of window 202 |
| `close` of tab 2, whichever tab is shown after it | tab 2, its place now |
| `close` of tab 3, whichever tab is shown after it | no tab: it was closed |

##### Example: a window through the menu

- **GIVEN** the note of tab 3 of window 101
- **WHEN** `open <url> --new-window --profile Work --allow-hid` opens window 300 through Safari's menu
- **THEN** stdout is `--window-id 300 --tab-in-window 1`, and the note of window 101 counts with `--profile` only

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

---
### Requirement: Spatial interference gradient for focus-existing

When a command that was given `--foreground` (such as `open <url> --foreground`) needs to reveal an existing Safari tab that is not currently focused, the system SHALL classify the interference level based on the spatial relationship between the target tab and the currently frontmost Safari context. The classification SHALL map to concrete behavior according to the following gradient. This gradient is for a command that was given `--foreground`. Without the flag the requirement "What the person is looking at stays" of `non-interference` applies instead (#494).

| Spatial layer | Condition | Behavior | Interference classification |
|---------------|-----------|----------|----------------------------|
| 1. Already focused | Target is the current tab of the front window | Bring Safari to the front; another app can cover it | Asked for by `--foreground` |
| 2. Same window | Target is a background tab within the front window | `set current tab of window N to tab T`, then bring Safari to the front | Asked for by `--foreground` |
| 3. Same Space | Target is in a different window sharing the caller's current macOS Space | Activate that window and, if needed, switch its current tab | Passively interfering; stderr warning SHALL be emitted |
| 4. Cross-Space | Target is in a window on a different macOS Space | Do NOT raise across Space; fall back to opening a new tab in the current Space | Non-interfering (the cross-Space target is left undisturbed) |

Which Space a window is in, and what follows when that is not known, SHALL be as the requirement "Spatial interaction gradient" of `human-emulation` says (#473).

Layer 4 has two exceptions. A match in the window in which the new tab would be made (the front window; with `--profile`, the front window of that profile) is not left alone: when it is in another Space, its tab SHALL be made the current one there, because a new tab would only be a second one next to it, the window and Safari SHALL NOT be raised, and stderr SHALL say so. This comes before layers 1 and 2: they are for a front window that is not known to be in another Space. A tab that is the current one there already needs no script, and stderr says the same. With `--profile` the new tab of layer 4 is made in the front window of that profile, wherever it is (#360).

This gradient SHALL apply uniformly to every command that performs focus-existing, not only `open`.

#### Scenario: Layer 1 — target already focused brings Safari forward

- **WHEN** user runs `safari-browser open https://example.com/ --foreground` and the front window, which is not in another Space, has its current tab at `https://example.com/`
- **THEN** the system SHALL NOT navigate or make a tab, and SHALL bring Safari to the front
- **AND** stderr SHALL contain no interference warning

#### Scenario: Layer 2 — same-window tab switch is silent

- **WHEN** user runs `safari-browser open https://b.example/ --foreground` and the front window, which is not in another Space, has two tabs (`a.example` current, `b.example` background)
- **THEN** the system SHALL switch the front window's current tab to the `b.example` tab and bring Safari to the front
- **AND** SHALL NOT emit a stderr interference warning

#### Scenario: Layer 3 — cross-window raise emits stderr warning

- **WHEN** `--foreground` is given, the target tab exists in window 2 and window 1 is currently frontmost, both in the same Space
- **THEN** the system SHALL activate window 2 (bringing it to front)
- **AND** SHALL switch window 2's current tab to the target tab if the target is not already current within window 2
- **AND** stderr SHALL contain a warning mentioning that a background window was raised

#### Scenario: Layer 4 — cross-Space target triggers new-tab fallback

- **WHEN** `--foreground` is given and the target tab exists in window 3 which is on macOS Space B
- **AND** the caller's current context is on Space A
- **AND** the window server reports that the window is on Space B
- **THEN** the system SHALL NOT raise window 3 or switch Space
- **AND** SHALL open a new tab in the front window of Space A navigated to the target URL
- **AND** stderr SHALL contain a note indicating an existing tab exists on another Space and was left undisturbed

#### Scenario: Space detection failure falls back to layer 3

- **WHEN** the window server does not say in which Space the window is
- **AND** a focus-existing operation needs to classify a cross-window target
- **THEN** the system SHALL proceed as if the target is in the same Space (layer 3: raise window)
- **AND** stderr SHALL contain a note indicating Space detection was unavailable. No permission would change that, so it names none

#### Scenario: Gradient applies to any focus-existing invocation

- **WHEN** a future command beyond `open` invokes focus-existing semantics with `--foreground` (e.g., a hypothetical `focus` subcommand)
- **THEN** its interference classification SHALL follow the same spatial gradient defined here
- **AND** SHALL NOT redefine the gradient behavior locally
