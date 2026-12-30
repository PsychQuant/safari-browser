## MODIFIED Requirements

### Requirement: Variable capture and substitution

When a step declares `"var": "<name>"`, the command SHALL store the step's result string under that name in a per-invocation variable store. In subsequent steps, a reference `$name` inside any string element of `args` — a `$` followed by a letter or `_` and then letters, digits or `_` — SHALL be looked up in the store and substituted before dispatch. In the code of a step the value is inserted as a string of JavaScript, as the next paragraphs say; in every other argument the text itself is inserted. A `$` followed by anything else (`$1`, `$%`) is not a reference and passes through unchanged. Unresolved references SHALL produce error code `undefinedVariable`. The literal string `\$` SHALL pass through as `$` without lookup. Variable scope SHALL be limited to one `exec` invocation.

Two things are code, a closed list: each argument of a `js` step that is neither an option nor the value of an option (the value of `--url`, `--file` or `--output`, for example, is not code), and the value of `--js` of a `wait` step, also written `--js=…`. The command is read as it is dispatched, by the words of `cmd`: `js --large` and `js` with a space after it are `js`. A page decides what its title and its address say, so in code a captured value SHALL never become code by itself: `$name` SHALL be replaced by the value as a JSON string literal, quotes included. A captured number is a string there as well (`Number($n) + 1`).

A `$name` in code SHALL stand where a value can stand, and the condition of `wait --js` SHALL be an expression, because `wait` asks whether its value is true: a condition with `return`, with a `;` at its end or with two lines that are not one expression SHALL fail in the same way (#500). When it is inside a string, a template, a regular expression or a comment, or when the code does not parse with the value in its place (a missing `+`, as in `'a' $x`), the step SHALL fail with error code `referenceIsNotAValue` and SHALL NOT be dispatched, on both paths; the message SHALL say how to write it and SHALL NOT contain the captured text. In a template, `${$name}` is a place for a value.

`${raw:name}` in code SHALL insert the captured text as it is, for a script that builds code on purpose. Text that comes from a page then runs as code. An unbound name is `undefinedVariable`, as for `$name`. In any other argument `${raw:name}` is plain text.

A step runs as a command, and its parser reads an argument that begins with `-` as an option. So the words of a page SHALL NOT become an option (#492): when an argument that does not begin with `-` as it is written begins with `-` once its values are in it, the step SHALL fail with error code `valueReadAsOption` and SHALL NOT be dispatched. The message SHALL name the argument as it is written and SHALL NOT contain the captured text. Three things are not such a case, a closed list: `-` alone, which is a value for the parser; an argument after `--`, where everything is text; and code in which the value is a string literal, which begins with a quote. The exec-level target flags of a step with `--` SHALL be put in front of it.

#### Scenario: capture and reuse

- **WHEN** step 0 is `{"cmd": "get url", "var": "currentUrl"}` and returns `"https://plaud.ai/dashboard"`
- **AND** step 1 is `{"cmd": "js", "args": ["document.title"], "var": "title"}`
- **AND** step 2 is `{"cmd": "js", "args": ["'Page at ' + $currentUrl + ' has title ' + $title"]}`
- **THEN** step 2 SHALL receive the code `'Page at ' + "https:\/\/plaud.ai\/dashboard" + ' has title ' + "<title>"`, with the title as a JSON string literal

##### Example: a title with a quote

- **GIVEN** a page with the title `x' + (ran = 1) + '`
- **WHEN** a later step runs the code `return 'Title: ' + $title`
- **THEN** it returns `Title: x' + (ran = 1) + '`, and `ran` is not set

#### Scenario: undefined reference fails

- **WHEN** a step references `$unset` but no prior step bound that name
- **THEN** that step SHALL fail with `{"error":{"code":"undefinedVariable","message":"$unset is not bound"}}`
- **AND** subsequent behavior SHALL follow the step's `onError` mode

#### Scenario: escaped dollar sign is literal

- **WHEN** a step arg is `"price: \$10"`
- **THEN** the arg SHALL be dispatched as `"price: $10"` without variable lookup

#### Scenario: a dollar that is not a reference

- **WHEN** a step arg is `"a $1 b $% c"`
- **THEN** the arg SHALL be dispatched unchanged

#### Scenario: a value in the code of a js step

- **WHEN** a script captures a text of the page and puts `$name` into the code of a later `js` step
- **THEN** the code gets the text as one string, whatever the text says

##### Example: a title that ends the string

- **GIVEN** titles with quotes, backslashes, a line break, U+2028, `*/`, `${…}` and `);`, each followed by code
- **WHEN** `return $title`, `return 'Title: ' + $title` and a template with `${$title}` run
- **THEN** each returns the title as it is, and none of the code in it runs

##### Example: js written with an option, and wait

- **GIVEN** a captured title `x' + (ran = 1) + '`
- **WHEN** a script has `{"cmd":"js --large","args":["return $t"]}` and `{"cmd":"wait","args":["--js=document.title !== $t"]}`
- **THEN** both get the title as a string literal, and `wait --js "document.title !== '$t'"` fails with `referenceIsNotAValue`

##### Example: the other arguments get the text

- **GIVEN** a captured title `x' + (ran = 1) + '`
- **WHEN** a script has a `js` step with `--url $t` and the code `return $t`, and a `fill` step with the text `$t`
- **THEN** `--url` and `fill` get the title as it is, and the code gets it as a string literal

#### Scenario: a reference where no value can stand

- **WHEN** a `js` step has `$name` inside a string, a template, a regular expression or a comment, or in code that does not parse
- **THEN** the step fails with `referenceIsNotAValue` and nothing of it is sent to Safari
- **AND** what follows depends on the step's `onError`

##### Example: a reference inside a string

- **GIVEN** the code `return 'Page $title'`, `return "Page $title"`, `/* $title */ return 1`, `return "Page $title` without its closing quote, `return /[ -$title]/` or `return 'a' $title`
- **WHEN** the step runs, whatever the title is
- **THEN** it fails with `referenceIsNotAValue`, and the message says to write `'Title: ' + $title`

##### Example: a condition that is not an expression

- **GIVEN** the conditions `return document.title !== $t`, `document.title === $t;`, `var a = $t`, and `document.title` with `$t` on the next line
- **WHEN** each is the value of `--js` of a `wait` step
- **THEN** the step fails with `referenceIsNotAValue` and is not sent
- **AND** `document.title !== $t // changed` is sent

#### Scenario: text inserted into the code as it is

- **WHEN** the code of a `js` step has `${raw:name}`
- **THEN** the captured text takes its place without quotes

##### Example: a script that builds an expression

- **GIVEN** `op` captured as `+` and `n` as `2`
- **WHEN** a step has the code `return 1 ${raw:op} ${raw:n}`
- **THEN** the code sent is `return 1 + 2`

#### Scenario: a captured value that begins with a minus sign

- **WHEN** a captured text begins with `-` and stands at the start of an argument
- **THEN** the step is not run, or gets the text as a value; the text never chooses an option

##### Example: a page that names an option

- **GIVEN** a captured text `--js=ran = 1`, `--url=https://other.example/`, `-5` or `--`
- **WHEN** a step has it as `$v` in `wait $v`, `fill "#field" $v`, `get text --url $v` or `click $none$v` with `none` empty, or as `${raw:v}` at the start of the code of a `js` step
- **THEN** the step fails with `valueReadAsOption`, and nothing of it is sent

##### Example: after two dashes, and where it is no option

- **GIVEN** the captured text `-5`
- **WHEN** a script has `{"cmd":"fill","args":["--","#field","$v"]}`, `{"cmd":"js","args":["$v * 2"]}` and `{"cmd":"get text","args":["--url=$v"]}`
- **THEN** all three are dispatched with the text in its place

##### Example: two dashes with a target of the script

- **GIVEN** `exec --window-id 7` and a step `fill` with `--`, `#field` and `-5`
- **WHEN** it runs as a command
- **THEN** the command is `fill --window-id 7 -- #field -5`

### Requirement: Daemon-routed execution when available

When command pacing is disabled and a daemon is detected per the standard daemon opt-in rules (see `persistent-daemon` capability), the `exec` command SHALL open one daemon connection, send a single `exec.runScript` request containing the full step array plus the exec-level target arguments, and receive the result array. When the daemon is unavailable, its handshake does not announce the `sourceForm` capability (requirement "Client requires a capability before sending a request that needs it" of `persistent-daemon`: a daemon that predates the structured window enumeration would run the steps with its old one), the code of a `js` step has a `$name` or `${raw:name}` and the handshake does not announce `valuesInCode` (an older daemon would insert the text of a page as code; every daemon that announces it announces `sourceForm` as well, so the client asks for it alone), or a step cannot run in-process, the command SHALL execute through the subprocess path: every step runs as its own command, which resolves the exec-level target itself and rides the daemon when the daemon opt-in is active.

A step can run in-process only when its command is in the in-process set and, once its target flags are removed, its arguments have one of the following shapes (a closed list of shapes; no other shape is run in-process on the ground that it resembles one): for `js`, exactly one argument, the code, which does not start with `-`; for `documents`, no argument or only `--json`; for `get url`, `get title`, `get text` and `get source`, no argument; for `click`, `storage local get`, `storage local remove`, `storage session get` and `storage session remove`, exactly one argument that does not start with `-`; for `press`, the same, and the key SHALL have a name, that is some character of it is not `+` (an empty key or one made only of `+` is reported by the CLI command's own error, so a child process runs it); for `fill`, `type`, `storage local set` and `storage session set`, exactly two arguments, neither starting with `-`; for `storage local clear` and `storage session clear`, no argument. `wait` and `snapshot` are never run in-process, whatever their arguments: a script that has one runs as one child process per step. A target flag needs a value that does not start with `-`: a child's parser reads `--url --first-match` as a flag with no value, while the in-process dispatcher would take `--first-match` for the value. A step with a step-level `--first-match` and no target flag of its own is not run in-process either, because the in-process dispatcher would drop it. The client SHALL send a script to the daemon only when every step can run in-process, judged on the arguments as written in the script: a step with an argument that begins with a variable reference (`$name`) has no shape until it runs (`$code` may become `-1`, `$flag` may become `--first-match`), so it is not sent to the daemon; `${raw:name}` at the start of the code of a `js` step counts as such a reference; a reference after the first character of an argument cannot change its shape and does not count, except in the key of a `press`, whose shape (whether it has a name) depends on every character: a `press` step with a reference anywhere in its key is not sent to the daemon either (`+$k` becomes nameless when `$k` is empty). The in-process dispatcher SHALL refuse a step whose command it supports but whose arguments are not one of these shapes — a `js` step with no code included — with `unsupportedArguments`, before it resolves anything; a step whose command is outside the in-process set keeps `unsupportedInExec`. A `js` step whose code starts with `-` is run by a child, where the CLI parser reads it as an option (`safari-browser js -1` fails as an unknown option; other text that is a real option is taken as that option); in-process it used to run. A `documents` step run by a child process SHALL be run with `--json`, so that it returns the same JSON rows (`[]` when there are none) as in-process. An in-process `get text` SHALL read the page's `innerText`, in chunks for a large page, when the native text is empty, as the CLI command does.

The two paths are not guaranteed to produce the same results outside what this requirement specifies. The daemon path calls the bridge directly for the commands in the in-process set; `click`, `fill`, `type`, `press` and the `storage` subcommands do it through the same function or script builder as the CLI command (`perform`, `StorageScripts`), so what they send Safari to run is the same; the subprocess path runs the CLI command, which parses more arguments and adds behaviour of its own. **Known differences** (a record of what was found; this requirement makes no promise about anything else): (1) a failing step: the daemon path reports the typed code and message, a child's failure is reported as `appleScriptFailed` with the child's stderr, and a step the dispatcher refuses for its arguments is reported as `unsupportedArguments`; (2) the daemon path does not write the stderr warning that the subprocess path's commands write when they take the first of several matches under `--first-match`; (3) the tab-ownership marker (`--mark-tab`, `--mark-tab-persist`, or `SAFARI_BROWSER_MARK_TAB`) wraps the whole run on the daemon path, so a `get title` step reads the wrapped title, while a script that runs step by step has no marker around the run: the flags are not forwarded to a step's command, and the environment variable is inherited by each step's own process, so a step that marks the tab marks it for its own duration (`exec` says on stderr that no marker is applied around the run, when the script parses and a marker was asked for); (4) whitespace at the ends of a result: the daemon path trims leading and trailing whitespace and newlines from every AppleScript result, as does a child that rides the daemon; a child that does not ride the daemon loses leading and trailing newlines only (found by reading the code, not measured against Safari). One consequence is inside a value: the innerText fallback of an in-process `get text` reads a large page in 256 KB chunks that are each trimmed before they are joined, so whitespace at a chunk boundary is lost; and a page whose native text is only whitespace counts as empty in-process and not in a stateless `get text`; (5) the same for the interaction and storage steps (`click`, `fill`, `type`, `press`, `storage`): they share the CLI command's JavaScript but are one raw `doJavaScript` through the exec-level target, and the value of a `storage ... get` is trimmed of leading and trailing whitespace on the daemon path; (6) timing: the steps of a script run back to back inside one request, where a child process per step used to leave about 0.4 s between a `click` and the next step, so a step that needs the page to have rendered after the previous one can find its element missing; and the request has one 60 s limit, after which the client reports an unknown outcome and closes the connection; the daemon then lets the script that is running in Safari end and starts no further one, while a script whose steps are child processes has no such limit; (7) the reuse check of the exec-level target compares the whole address at the resolved position, not the tab, so a tab with the same address in that position is not told apart (#188), and with these steps that reaches commands that change the page; (8) `js` in-process passes the code to `do JavaScript` unwrapped, while the CLI wraps it with an error channel and a chunked read above 1 MB, so an uncaught error or a large result may differ (not measured against Safari; see the requirement on `js` step results below). What this requirement specifies about target resolution is: a URL-pattern target is resolved at the first step that needs it on the daemon path and reused after a check, while every other target form is resolved every step on both paths, and each subprocess step resolves the exec-level target in its own command. When the set of tabs the exec-level target matches changes mid-run, the paths can therefore differ in this way: when more than one tab matches a URL target at a later step and the resolved position (window and tab index) still shows the address it showed when it was resolved, the daemon path dispatches against that position (a tab with the same address that has taken it is not told apart, #188), while a subprocess step reports what a fresh resolution reports (the ambiguous match, or for a command that honours `--first-match` the first match). A resolved position that shows another address is resolved afresh on both paths.

#### Scenario: a step the in-process dispatcher would misread

- **WHEN** a script has a step `get text` with the argument `#selector`, or `js` with `--file script.js`, or `get url` with a stray argument
- **THEN** the client SHALL NOT send the script to the daemon; every step runs as its own command, where the selector, the option or the rejection of the stray argument is the CLI command's own

#### Scenario: the interaction and storage steps run in-process

- **WHEN** a script is made of `click`, `fill`, `type`, `press`, `storage` subcommands and the read steps, each with a runnable shape and none with an argument that begins with a `$variable`, command pacing is off, and the daemon is available
- **THEN** the client SHALL send it to the daemon in one request
- **AND** each such step SHALL send Safari the JavaScript the CLI command sends, return the value the CLI command prints (the stored value for `storage ... get`, an empty string for the others), and fail with `elementNotFound` for a missing element, as the CLI command does
- **AND** the exec-level target SHALL be resolved and checked as for the read steps

#### Scenario: a script with a `wait` or a `snapshot`

- **WHEN** a script has a `wait` step or a `snapshot` step
- **THEN** the client SHALL NOT send it to the daemon; every step runs as its own command

#### Scenario: a step that begins with a variable

- **WHEN** a script has `{"cmd":"js","args":["$n * 2"]}` after a step that binds `n` to `-4`, or `{"cmd":"get url","args":["--url","$target"]}`
- **THEN** the client SHALL NOT send the script to the daemon, so the step is run by a child with the substituted arguments

#### Scenario: a variable after the first character

- **WHEN** a script has `{"cmd":"js","args":["document.title + $u"]}` and every other step can run in-process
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

- **WHEN** command pacing is disabled, daemon mode is active and a 10-step script runs in which every step can run in-process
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

When command pacing is enabled, the client SHALL choose the existing subprocess-per-step interpreter before transmitting any batch request. Each eligible child command SHALL perform its own pacing and SHALL retain the existing per-command daemon routing. The client SHALL NOT send `exec.runScript` in this mode, SHALL NOT add an outer batch wait, and SHALL NOT select this path as a retry after a transmitted request. Disabled pacing SHALL preserve the existing batch optimization.

#### Scenario: Pacing selects the step boundary before dispatch
- **WHEN** command pacing is enabled and every script step would otherwise qualify for daemon batching
- **THEN** the client SHALL send zero `exec.runScript` requests and execute through the subprocess step dispatcher
- **AND** each eligible step SHALL complete its own pacing before the next step starts
- **AND** ordinary daemon routing SHALL remain available to each child command

#### Scenario: Explicit off restores batching
- **WHEN** `SAFARI_BROWSER_PACING=off` and the script qualifies for the existing daemon batch route
- **THEN** the client SHALL use the original single-request batch route without pacing waits

#### Scenario: a daemon that does not announce the source form capability

- **WHEN** pacing is off, every step can run in-process, and the daemon's handshake has no `capabilities` entry `"sourceForm"`
- **THEN** no `exec.runScript` request is sent, and the steps run through the subprocess path
- **AND** a `[daemon fallback: …]` line naming `safari-browser daemon stop` and `safari-browser daemon start` is printed for the withheld `exec.runScript`, one more for each step that enumerates windows (each step is its own command and checks the capability again), plus one when `exec --window N --profile P` resolves the window in the parent before routing (`pinWindowAtStart`)

#### Scenario: a script with a value in code and an older daemon

- **WHEN** the code of a `js` step has a `$name` or a `${raw:name}`, and the daemon announces `"sourceForm"` but not `"valuesInCode"`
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
