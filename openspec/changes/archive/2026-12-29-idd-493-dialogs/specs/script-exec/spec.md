## ADDED Requirements

### Requirement: A dialog of a step

A step SHALL accept `dialog`, an object with `from`, `message` and `button`, all text, and `within`, a whole number of milliseconds from 1 to 600000, 10000 if it is left out: a dialog is in time when a look sees it that began by then, and the look for the press as well; the time starts when the command is started, and what it needs to come up counts (#493). A `message` or a `button` without a character that can be seen SHALL be refused, because Accessibility does not tell an empty text from a missing one. It is for the commands `click`, `fill`, `js`, `press` and `type`, and SHALL be refused for every other one. `from` is the address in the heading of the dialog: scheme, host and, if it has one, port, with nothing behind it. `message` is the whole text that the page gives the dialog. `button` is the title of a button.

The program SHALL look for the dialog while the command of the step runs, because a page stands still until its dialog is answered, and only in the window of the step. The tab is looked up once, before the step, with the target of the step or, where it names none, that of the run, and the command gets this very tab, by its window id and its position, so that both are about the same one. A target that is an address stays an address, because another page can stand at that position by then; the command looks for it again and fails when it is gone. A target of the step stays among its words, where a secret in it is treated as in any other word. It SHALL press the button when all of these hold, and only then:

1. the dialog has two texts, the heading that Safari writes and what the page says;
2. the heading has one address, and it is `from`. The address is taken out of the heading without a look at `from`. Behind a quotation mark or an opening bracket it goes to the mark that closes it, which there has to be once. Else it stands behind nothing, white space, a colon, also a full-width one, or a letter that is not ASCII, and goes to the next white space or full-width colon, without a colon at its end. Behind it, up to the next white space, nothing in ASCII may follow but a colon, a quotation mark, `)` or `>`: else it is not known where it ends, and the heading does not count;
3. what the page says is `message`, byte for byte, apart from line breaks at the ends;
4. one button, and not two, has the title `button`, apart from white space at the ends and from the ways in which Unicode writes one letter;
5. there is no field to write in, as a `prompt` has.

When the look before the step has found no dialog, and again just before the press, Safari SHALL be asked which tab the window shows. When it is another one by its place, the run ends, the first time before the command runs; without an answer the program looks again, until the time is over. Then the dialog SHALL be read again, has to be the first right one that was seen, with the same texts and buttons, and is judged by the same five points; when that one is gone or another one is there, the run ends. The press uses Accessibility, so it needs that permission, moves no pointer and brings nothing to the front. No button is ever pressed that the script does not name, and no second dialog is answered. A dialog that has two texts and buttons and is another one ends the run at once, also when the right one would follow; one that has less can be on its way up, or on its way out, and is looked at again as long as it has nothing that the first look at it did not have, or only more; once it is gone, no later one is answered. This goes on until the time is over.

The program cannot know which code of the page opened a dialog. One that a timer of the same page puts up after the look before the step is answered as well when it is the same in all points, and so is one that takes the place of the first between two looks and has the same texts and buttons, one of a tab that comes to the front in the moment between the question to Safari and the press, or one of another page of the same address that takes the place of the tab in its window, or that stands in this window when the command finds the page of `--url` in another one, in the moment after the lookup. A target that is no address means the page that stands at this place when the command gets there, as it does without a `dialog`.

Whatever keeps the dialog from being answered SHALL end the run, whatever `onError` says: the next steps count on the answer. The error is `dialogNotPressed` when no button was pressed, and `dialogNotOver` when one was, or may have been, and it is not known that all is over. When the step itself fails before a press and a whole look after that sees no dialog, its error is recorded, and `onError` and `after` count as without a `dialog`; with a dialog open, or when the window does not show the tab of the step any more, the error is `dialogNotPressed`, and `dialogNotOver` after a press. A dialog that is on its way out may lack its texts, but not one of several buttons: that can be another one. The step is over when its command has ended and a whole look after that sees no dialog. Only then `after` is asked. The look sees the tab that the window shows: when a command that succeeded brought another tab to the front, as a link that opens one does, a dialog in the tab of the step is not seen.

References are values in the three texts, as in the arguments of a step. An error SHALL quote what the dialog says, without the secrets of the run.

#### Scenario: A dialog of a step

- **WHEN** a step with `dialog` runs and its page opens a dialog
- **THEN** the button is pressed when where it comes from, its whole text and the button are those of the script, and the run ends with an error when one of them is another

##### Example: what is pressed

- **GIVEN** `click #send` with `"dialog": {"from": "https://forms.example", "message": "確定送出？", "button": "好"}`
- **WHEN** the click opens a dialog whose heading is `來自「https://forms.example」：`, whose text is `確定送出？` and whose buttons are `取消` and `好`, or the page opens it a moment after the click is over
- **THEN** `好` is pressed once, the step is `ok`, and the next step runs

##### Example: one of the three is another

| The dialog | Pressed | Error |
|---|---|---|
| says `確定刪除？`, or `全部刪除。確定送出？`, or has a space behind the text | nothing | `dialogNotPressed` |
| comes from `https://forms.example.org`, or from `https://forms.example:8443` | nothing | `dialogNotPressed` |
| comes from `https://evil.example`, and the page writes `https://forms.example` into its text | nothing | `dialogNotPressed` |
| has `https://forms.example)` between the marks of the heading | nothing | `dialogNotPressed` |
| has no heading, or a third text | nothing | `dialogNotPressed` |
| has no button `好`, or two | nothing | `dialogNotPressed` |
| has a field to write in, also when its buttons cannot be seen yet | nothing | `dialogNotPressed` |
| is another one, and the right one comes a moment later | nothing | `dialogNotPressed` |

##### Example: when nothing is pressed

| What happens | The step runs | Error |
|---|---|---|
| no dialog comes within the time | yes | `dialogNotPressed` |
| only another window has a dialog | yes | `dialogNotPressed` |
| the window cannot be read whole within the time | yes | `dialogNotPressed` |
| the window has a dialog before the step | no | `dialogNotPressed` |

##### Example: a tab that its window does not show

- **WHEN** the window of the step shows another tab
- **THEN** the step is not run, because the dialog of such a tab is not on the screen, and the error says so

##### Example: another tab by then

- **WHEN** the dialog is the right one, and the window shows another tab just before the press, or Safari does not say which one until the time is over
- **THEN** nothing is pressed, and the error is `dialogNotPressed`

##### Example: the window of the step

| Target of the run | Step | Looked at |
|---|---|---|
| none | `click #send --url work.example/b1` | the window that shows this tab |
| `--window-id 5822` | `click #send` | window 5822 |
| `--window-id 4711` | `click #send --profile Work` | the first window of `Work` |

##### Example: after the press

- **WHEN** the page opens a second dialog after the first was answered, also one that says the same, or one with another text or other buttons, also when only a part of it is seen
- **THEN** it is not answered, and the error is `dialogNotOver`
- **AND** a dialog that is still seen for a moment after the press is not pressed again, and the step is `ok` once it is gone
- **AND** when it is not known whether Safari took the press, the error is `dialogNotOver`; when it is known that it did not, `dialogNotPressed`; in both cases nothing is pressed again

##### Example: the same tab for both

| The step, which has a `dialog` | The command that runs |
|---|---|
| `click #send`, with the first tab of window 4711 in front | `click --window-id 4711 --tab-in-window 1 #send` |
| `click #send --profile Work` | the same with the tab that the first window of `Work` shows, and `--profile=Work` |
| `click #send --url work.example/b1` | `click #send --url work.example/b1` |

##### Example: a target that is not found

- **WHEN** no tab, or more than one, has the address of `--url`, and `onError` is `continue`
- **THEN** the step is not run, and the error is `dialogNotPressed`

##### Example: a step that fails while a dialog is open

- **WHEN** `click` fails with a timeout, `onError` is `continue`, and a dialog is open
- **THEN** nothing is pressed, the error is `dialogNotPressed` and has the error of the click, and the next step does not run

##### Example: a step that fails and a tab that is not shown

- **WHEN** `click` fails with a timeout, `onError` is `continue`, no dialog is seen, and the window shows another tab by then
- **THEN** the run ends, with `dialogNotPressed`, or with `dialogNotOver` after a press, because a dialog can be open in the tab of the step

##### Example: a step that fails before its dialog

- **WHEN** `click` finds no element and `onError` is `continue`
- **THEN** the error is that of the click, nothing is pressed, and the next step runs
- **AND** a command that the program refuses as it is written, as with an option that it does not have, fails in the same way, and no dialog is answered meanwhile; one that only tells about itself, as with `--help`, is `dialogNotPressed`

##### Example: what is refused before the run

- **WHEN** `dialog` belongs to `get url`, `documents`, `wait`, `snapshot` or `storage local clear`, lacks one of the three texts, has another key, or has a `from` such as `forms.example` or `https://forms.example/a`
- **THEN** the script is refused with `invalidStepSchema`, and nothing runs

##### Example: values in it

- **GIVEN** `"message": "送出 $n 號？"`, and `n` with the value `7`
- **WHEN** the dialog says `送出 7 號？`
- **THEN** the button is pressed
- **AND** when a name has no value, or a value that is known only during the run makes `from` no address, the step is not run and the error is `dialogNotPressed`; `script run` refuses an argument that does so before the first step

##### Example: the daemon

- **WHEN** a script has a step with a `dialog` and the daemon is available
- **THEN** the script is not sent to the daemon

## MODIFIED Requirements

### Requirement: Step object schema

Each step object SHALL support the following keys, all optional except `cmd`:

| Key | Type | Required | Meaning |
|---|---|---|---|
| `cmd` | string | yes | Subcommand name, e.g., `"click"`, `"get url"`, `"storage local get"` |
| `args` | array of strings | no (default `[]`) | Positional arguments to the subcommand |
| `var` | string | no | Name under which to bind this step's result for later reference |
| `if` | string | no | Expression evaluated against captured variables; step skipped when false |
| `before`, `after` | object | no | What has to be true before and after the step (see "Checks of a step", #493) |
| `dialog` | object | no | The native dialog that the step may answer (see "A dialog of a step", #493) |
| `onError` | string | no (default `"abort"`) | `"abort"` or `"continue"` |
| `pacing` | string | no | `"cauchy"` or `"off"`: the pacing of this step (see `command-pacing`); any other value is `invalidStepSchema` |

Unknown keys SHALL be rejected with error code `invalidStepSchema`. This is strict by design — typos like `"command"` for `"cmd"` fail loudly rather than being silently ignored.

#### Scenario: minimal step object

- **WHEN** a step is `{"cmd": "get url"}`
- **THEN** the command SHALL execute `get url` with no args and no variable binding

#### Scenario: a pacing that is not one

- **WHEN** a step has a `pacing` that is neither `"cauchy"` nor `"off"`
- **THEN** parsing fails with `invalidStepSchema`, and no step runs

##### Example: the values

- **WHEN** a script of one step has the pacing `"fast"`, `true` or `null`
- **THEN** each is `invalidStepSchema`

#### Scenario: unknown key is rejected

- **WHEN** a step contains `{"cmd": "click", "command": "button"}`
- **THEN** parsing SHALL fail with `{"error":{"code":"invalidStepSchema","message":"unknown key 'command' in step 0"}}`
- **AND** no steps SHALL execute

##### Example: a check with a key that it does not have

- **GIVEN** a step whose `after` has `js`, `equals` and `x`, one whose `before` has `within`, and one whose `before` has no `equals`
- **WHEN** the script is read
- **THEN** each is refused with a message that names the key, and nothing runs

---
### Requirement: Daemon-routed execution when available

When command pacing is disabled, no step has `"pacing": "cauchy"` (see `command-pacing`) and a daemon is detected per the standard daemon opt-in rules (see `persistent-daemon` capability), the `exec` command SHALL open one daemon connection, send a single `exec.runScript` request containing the full step array plus the exec-level target arguments, and receive the result array. When the daemon is unavailable, its handshake does not announce the `sourceForm` capability (requirement "Client requires a capability before sending a request that needs it" of `persistent-daemon`: a daemon that predates the structured window enumeration would run the steps with its old one), the code of a `js` step has a `$name` or `${raw:name}` and the handshake does not announce `valuesInCode` (an older daemon would insert the text of a page as code; every daemon that announces it announces `sourceForm` as well, so the client asks for it alone), or a step cannot run in-process, the command SHALL execute through the subprocess path: every step runs as its own command, which resolves the exec-level target itself and rides the daemon when the daemon opt-in is active. That command SHALL be the program file that runs, by its path, whatever name it was called by (#289).

A step can run in-process only when its command is in the in-process set and, once its target flags are removed, its arguments have one of the following shapes (a closed list of shapes; no other shape is run in-process on the ground that it resembles one): for `js`, exactly one argument, the code, which does not start with `-`; for `documents`, no argument or only `--json`; for `get url`, `get title`, `get text` and `get source`, no argument; for `click`, `storage local get`, `storage local remove`, `storage session get` and `storage session remove`, exactly one argument that does not start with `-`; for `press`, the same, and the key SHALL have a name, that is some character of it is not `+` (an empty key or one made only of `+` is reported by the CLI command's own error, so a child process runs it); for `fill`, `type`, `storage local set` and `storage session set`, exactly two arguments, neither starting with `-`; for `storage local clear` and `storage session clear`, no argument. `wait` and `snapshot` are never run in-process, whatever their arguments: a script that has one runs as one child process per step. A target flag needs a value that does not start with `-`: a child's parser reads `--url --first-match` as a flag with no value, while the in-process dispatcher would take `--first-match` for the value. A step with a step-level `--first-match` and no target flag of its own is not run in-process either, because the in-process dispatcher would drop it. A step with a `before`, an `after` or a `dialog` is not run in-process either ("Checks of a step", "A dialog of a step"), because an older daemon does not know them. The client SHALL send a script to the daemon only when every step can run in-process, judged on the arguments as written in the script: a step with an argument that begins with a variable reference (`$name`) has no shape until it runs, because what it begins with is not known, so it is not sent to the daemon; `${raw:name}` at the start of the code of a `js` step counts as such a reference; a reference after the first character of an argument cannot change its shape and does not count, except in the key of a `press`, whose shape (whether it has a name) depends on every character: a `press` step with a reference anywhere in its key is not sent to the daemon either (`+$k` becomes nameless when `$k` is empty). The in-process dispatcher SHALL refuse a step whose command it supports but whose arguments are not one of these shapes — a `js` step with no code included — with `unsupportedArguments`, before it resolves anything; a step whose command is outside the in-process set keeps `unsupportedInExec`. A `js` step whose code starts with `-` is run by a child, where the CLI parser reads it as an option (`safari-browser js -1` fails as an unknown option; other text that is a real option is taken as that option); in-process it used to run. A `documents` step run by a child process SHALL be run with `--json`, so that it returns the same JSON rows (`[]` when there are none) as in-process. An in-process `get text` SHALL read the page's `innerText`, in chunks for a large page, when the native text is empty, as the CLI command does.

The two paths are not guaranteed to produce the same results outside what this requirement specifies. The daemon path calls the bridge directly for the commands in the in-process set; `js`, `click`, `fill`, `type`, `press` and the `storage` subcommands do it through the same function or script builder as the CLI command (`JSCommand.value`, `perform`, `StorageScripts`), so what they send Safari to run is the same; the subprocess path runs the CLI command, which parses more arguments and adds behaviour of its own. **Known differences** (a record of what was found; this requirement makes no promise about anything else): (1) a failing step: the daemon path reports the typed code and message, a child's failure is reported as `appleScriptFailed` with the child's stderr, less what requirement "Exec subprocess stderr delivery" leaves out, and a step the dispatcher refuses for its arguments is reported as `unsupportedArguments`; (2) the daemon path does not write the stderr warning that the subprocess path's commands write when they take the first of several matches under `--first-match`; (3) the tab-ownership marker (`--mark-tab`, `--mark-tab-persist`, or `SAFARI_BROWSER_MARK_TAB`) wraps the whole run on the daemon path, so a `get title` step reads the wrapped title, while a script that runs step by step has no marker around the run: the flags are not forwarded to a step's command, and the environment variable is inherited by each step's own process, so a step that marks the tab marks it for its own duration (`exec` says on stderr that no marker is applied around the run, when the script parses and a marker was asked for); (4) whitespace at the ends of a result: the daemon path trims leading and trailing whitespace and newlines from every AppleScript result, as does a child that rides the daemon; a child that does not ride the daemon loses leading and trailing newlines only (found by reading the code, not measured against Safari). The value of a `js` step is not one of these: it comes in a frame, so on both paths only the newlines at its ends are lost (measured in Safari 27.4 before that: `"  two  "` was `two` in the daemon, #244). A value that comes with a mark in front, that of a `storage ... get` for one, keeps what it begins with on both paths, but for line ends, which a child process loses (#569). One consequence is inside a value: the innerText fallback of an in-process `get text` reads a large page in 256 KB chunks that are each trimmed before they are joined, so whitespace at a chunk boundary is lost; and a page whose native text is only whitespace counts as empty in-process and not in a stateless `get text`; (5) the same for the interaction and storage steps (`click`, `fill`, `type`, `press`, `storage`): they share the CLI command's JavaScript and the way it takes the answer (#569), through the exec-level target, and the value of a `storage ... get` is trimmed of trailing whitespace on the daemon path; (6) timing: the steps of a script run back to back inside one request, where a child process per step used to leave about 0.4 s between a `click` and the next step, so a step that needs the page to have rendered after the previous one can find its element missing; and the request has one 60 s limit, after which the client reports an unknown outcome and closes the connection; the daemon then lets the script that is running in Safari end and starts no further one except to put the page back as it was (requirement "A request whose client is gone is cancelled" of `persistent-daemon`), while a script whose steps are child processes has no such limit; (7) the reuse check of the exec-level target compares the whole address at the resolved position, not the tab, so a tab with the same address in that position is not told apart (#188), and with these steps that reaches commands that change the page. The code of a `js` step is no difference any more: both paths run it in the same way (#283; see the requirement on `js` step results below). What this requirement specifies about target resolution is: a URL-pattern target is resolved at the first step that needs it on the daemon path and reused after a check, while every other target form is resolved every step on both paths, and each subprocess step resolves the exec-level target in its own command. When the set of tabs the exec-level target matches changes mid-run, the paths can therefore differ in this way: when more than one tab matches a URL target at a later step and the resolved position (window and tab index) still shows the address it showed when it was resolved, the daemon path dispatches against that position (a tab with the same address that has taken it is not told apart, #188), while a subprocess step reports what a fresh resolution reports (the ambiguous match, or for a command that honours `--first-match` the first match). A resolved position that shows another address is resolved afresh on both paths.

#### Scenario: a step the in-process dispatcher would misread

- **WHEN** a script has a step `get text` with the argument `#selector`, or `js` with `--file script.js`, or `get url` with a stray argument
- **THEN** the client SHALL NOT send the script to the daemon; every step runs as its own command, where the selector, the option or the rejection of the stray argument is the CLI command's own

#### Scenario: the interaction and storage steps run in-process

- **WHEN** a script is made of `click`, `fill`, `type`, `press`, `storage` subcommands and the read steps, each with a runnable shape, none with an argument that begins with a `$variable` or with `"pacing": "cauchy"` and none with a check or a `dialog`, command pacing is off, and the daemon is available
- **THEN** the client SHALL send it to the daemon in one request
- **AND** each such step SHALL send Safari the JavaScript the CLI command sends, return the value the CLI command prints (the stored value for `storage ... get`, an empty string for the others), and fail with `elementNotFound` for a missing element, as the CLI command does
- **AND** the exec-level target SHALL be resolved and checked as for the read steps

#### Scenario: a step with a check

- **WHEN** a step of the script has a `before`, an `after` or a `dialog`, and the daemon is available
- **THEN** the client SHALL NOT send the script to the daemon, and the note about a marker that cannot be applied SHALL name this reason among the others

##### Example: one check is enough

| The step | Runs |
| ----- | ----- |
| `get url` with only a `before` | as its own command |
| `get url` with only an `after` | as its own command |
| `click` with only a `dialog` | as its own command |
| `get url` | in the daemon |

#### Scenario: a script with a `wait` or a `snapshot`

- **WHEN** a script has a `wait` step or a `snapshot` step
- **THEN** the client SHALL NOT send it to the daemon; every step runs as its own command

#### Scenario: a step that begins with a variable

- **WHEN** a script has `{"cmd":"js","args":["$n * 2"]}` after a step that binds `n` to `-4`, or `{"cmd":"get url","args":["--url","$target"]}`
- **THEN** the client SHALL NOT send the script to the daemon, so the step is run by a child with the substituted arguments

#### Scenario: a variable after the first character

- **WHEN** a script has `{"cmd":"js","args":["document.title + $u"]}`, every other step can run in-process, and no step has `"pacing": "cauchy"`
- **THEN** the script is eligible for the daemon, because a reference that does not begin the argument cannot change its shape

#### Scenario: a target flag whose value is an option

- **WHEN** a step has the arguments `--url --first-match`
- **THEN** the client SHALL NOT send the script to the daemon

#### Scenario: a marker that cannot be applied

- **WHEN** `exec --mark-tab` runs a script that is not sent to the daemon
- **THEN** a note on stderr SHALL say that no marker is applied around the run

#### Scenario: a step-level first-match without a target flag

- **WHEN** a step has `--first-match` and no target flag of its own
- **THEN** it is not run in-process, so the child honours the flag

#### Scenario: documents returns the same rows on both paths

- **WHEN** a script has a `documents` step and Safari has no tabs
- **THEN** the result is `[]` whether the step ran in-process or as a child

#### Scenario: an empty native text falls back to innerText in-process

- **WHEN** a `get text` step runs in-process and the page's native text is empty
- **THEN** the step returns the page's `innerText`, as `safari-browser get text` does

#### Scenario: daemon path shares one connection

- **WHEN** command pacing is disabled, daemon mode is active and a 10-step script runs in which every step can run in-process and none has `"pacing": "cauchy"`
- **THEN** only one socket connection SHALL be opened for the lifetime of the `exec` invocation
- **AND** no per-step connection overhead SHALL appear in telemetry

#### Scenario: daemon unavailable triggers the subprocess fallback

- **WHEN** the daemon opt-in signals indicate a daemon mode but the socket is missing
- **THEN** a `[daemon fallback: <reason>]` warning SHALL appear on stderr
- **AND** the script SHALL execute through the subprocess path
- **AND** each step's own command SHALL resolve the exec-level target

#### Scenario: a second matching tab appears mid-run

- **WHEN** an exec run with `--url plaud` has dispatched step 1 against the only matching tab, and a second tab starts matching `plaud` before step 2 while the resolved position still shows the same address
- **THEN** the daemon path SHALL dispatch step 2 against the resolved position, without a further enumeration
- **AND** a subprocess step SHALL resolve afresh and report the ambiguous match, or with `--first-match` on a command that honours it take the first match

When command pacing is enabled, the client SHALL choose the existing subprocess-per-step interpreter before transmitting any batch request. Each eligible child command SHALL perform its own pacing and SHALL retain the existing per-command daemon routing. The client SHALL NOT send `exec.runScript` in this mode, SHALL NOT add an outer batch wait, and SHALL NOT select this path as a retry after a transmitted request. The same holds when only a step has `"pacing": "cauchy"`. Otherwise disabled pacing SHALL preserve the existing batch optimization.

#### Scenario: the program of a step

- **WHEN** a script runs step by step
- **THEN** each step runs the same program file as `exec`

##### Example: called by its name

- **GIVEN** `safari-browser exec`, found through `PATH`, in a directory without a file of that name, and in one with another program of that name
- **WHEN** a script of one step runs step by step
- **THEN** in both the step runs the program found through `PATH`, and the other program does not run

#### Scenario: Pacing selects the step boundary before dispatch
- **WHEN** command pacing is enabled and every script step would otherwise qualify for daemon batching
- **THEN** the client SHALL send zero `exec.runScript` requests and execute through the subprocess step dispatcher
- **AND** each eligible step SHALL complete its own pacing before the next step starts
- **AND** ordinary daemon routing SHALL remain available to each child command

#### Scenario: Explicit off restores batching
- **WHEN** `SAFARI_BROWSER_PACING=off`, no step has `"pacing": "cauchy"`, and the script qualifies for the existing daemon batch route
- **THEN** the client SHALL use the original single-request batch route without pacing waits

#### Scenario: a daemon that does not announce the source form capability

- **WHEN** pacing is off, no step has `"pacing": "cauchy"`, every step can run in-process, and the daemon's handshake has no `capabilities` entry `"sourceForm"`
- **THEN** no `exec.runScript` request is sent, and the steps run through the subprocess path
- **AND** a `[daemon fallback: …]` line naming `safari-browser daemon stop` and `safari-browser daemon start` is printed for the withheld `exec.runScript`, one more for each step that enumerates windows (each step is its own command and checks the capability again), plus one when `exec --window N --profile P` resolves the window in the parent before routing (`pinWindowAtStart`)

#### Scenario: a script with a value in code and an older daemon

- **WHEN** the code of a `js` step has a `$name` or a `${raw:name}`, pacing is off, no step has `"pacing": "cauchy"`, and the daemon announces `"sourceForm"` but not `"valuesInCode"`
- **THEN** no `exec.runScript` request is sent, one `[daemon fallback: …]` line is printed, and the script runs step by step

##### Example: the daemon does not announce it

- **GIVEN** a daemon that announces only `"sourceForm"`
- **WHEN** a script has the code `return 'a' + $t`, and another script has the code `1`
- **THEN** the first script is not sent, and the second one is

#### Scenario: The client reaches its limit

- **WHEN** the client ends its wait for a script that runs in the daemon and closes the connection
- **THEN** the steps that have not started by then do not run

##### Example: two of three steps do not run

- **GIVEN** a script of three steps in the daemon, and a client that closes its connection while the first step runs
- **WHEN** the first step has ended
- **THEN** the second and third step have not started, and the daemon answers the next client
