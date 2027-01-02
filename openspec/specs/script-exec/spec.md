# script-exec Specification

## Purpose

TBD - created by archiving change 'script-exec-command'. Update Purpose after archive.

## Requirements

### Requirement: `exec` subcommand reads a JSON script from file or stdin

The CLI SHALL expose `safari-browser exec` as a new subcommand. It SHALL accept a JSON-script document from either `--script <path>` (file path, with tilde expansion) or standard input when no `--script` is provided. The script SHALL be a JSON array whose elements are step objects as defined in Requirement: Step object schema. Non-array roots SHALL be rejected with error code `invalidScriptFormat`.

#### Scenario: reading script from file

- **WHEN** a user runs `safari-browser exec --script /tmp/steps.json`
- **AND** the file exists and contains a valid JSON array of step objects
- **THEN** the command SHALL execute each step in document order
- **AND** SHALL emit a result array on stdout per Requirement: Exec emits a structured result array

#### Scenario: reading script from stdin

- **WHEN** a user runs `safari-browser exec` with a JSON array piped to stdin
- **THEN** the command SHALL read until EOF
- **AND** SHALL execute the steps identically to the `--script` path

#### Scenario: malformed JSON is rejected before execution

- **WHEN** the input is not valid JSON or the root is not an array
- **THEN** the command SHALL exit non-zero with `{"error":{"code":"invalidScriptFormat","message":"..."}}` on stderr
- **AND** SHALL NOT execute any steps


<!-- @trace
source: script-exec-command
updated: 2026-04-25
code:
-->

---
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


<!-- @trace
source: script-exec-command
updated: 2026-04-25
code:
-->

---
### Requirement: Variable capture and substitution

When a step declares `"var": "<name>"`, the command SHALL store the step's result string under that name in a per-invocation variable store. In subsequent steps, a reference `$name` inside any string element of `args` — a `$` followed by a letter or `_` and then letters, digits or `_` — SHALL be looked up in the store and substituted before dispatch. In the code of a step the value is inserted as a string of JavaScript, as the next paragraphs say; in every other argument the text itself is inserted. A `$` followed by anything else (`$1`, `$%`) is not a reference and passes through unchanged. Unresolved references SHALL produce error code `undefinedVariable`. The literal string `\$` SHALL pass through as `$` without lookup. Variable scope SHALL be limited to one `exec` invocation.

Two things are code, a closed list: each argument of a `js` step that is neither an option nor the value of an option (the value of `--url`, `--file` or `--output`, for example, is not code), and the value of `--js` of a `wait` step, also written `--js=…`. The command is read as it is dispatched, by the words of `cmd`: `js --large` and `js` with a space after it are `js`. A page decides what its title and its address say, so in code a captured value SHALL never become code by itself: `$name` SHALL be replaced by the value as a JSON string literal, quotes included. A captured number is a string there as well (`Number($n) + 1`).

A `$name` in code SHALL stand where a value can stand, and a condition of `wait --js` that has a `$name` SHALL be an expression, because `wait` asks whether its value is true: one that is a statement, such as `return document.title !== $t`, one with a `;` behind it, two lines that are not one expression, or one whose parentheses are not in pairs, such as `$t); (1`, which closes the ones that `wait` puts around it (#514), SHALL fail in the same way (#500). A condition without a `$name` is not checked for that, one that has only `${raw:name}` neither: the captured text is put in, and the condition is sent, unless it is an argument of its own and that text makes it begin with `-`: then the step stops with `valueReadAsOption`, as with any other argument. Written as `--js=${raw:name}` it is sent. When it is inside a string, a template, a regular expression or a comment, or when the code does not parse with the value in its place (a missing `+`, as in `'a' $x`), the step SHALL fail with error code `referenceIsNotAValue` and SHALL NOT be dispatched, on both paths; the message SHALL say how to write it, that a condition is an expression whose parentheses are in pairs, and SHALL NOT contain the captured text. In a template, `${$name}` is a place for a value.

`${raw:name}` in code SHALL insert the captured text as it is, for a script that builds code on purpose. Text that comes from a page then runs as code. An unbound name is `undefinedVariable`, as for `$name`. In any other argument `${raw:name}` is plain text.

A step runs as a command, and its parser reads an argument that begins with `-` as an option. So the words of a page SHALL NOT become an option (#492): when an argument that does not begin with `-` as it is written begins with `-` once its values are in it, the step SHALL fail with error code `valueReadAsOption` and SHALL NOT be dispatched. The message SHALL name the argument as it is written, SHALL say what to write instead, for a value (`--` in front) and for the value of an option (`--url=$v`), and SHALL NOT contain the captured text. Three things are not such a case, a closed list: `-` alone, which is a value for the parser; an argument after `--`, where everything is text; and code in which the value is a string literal, which begins with a quote. The exec-level target flags of a step with `--` SHALL be put in front of it. A `--` counts wherever it is written, in `args` or in `cmd` (`fill --`), and only for what follows it.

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

- **GIVEN** the conditions `return document.title !== $t`, `document.title === $t;`, `var a = $t`, `$t); (1`, `$t]; [1`, and `document.title` with `$t` on the next line
- **WHEN** each is the value of `--js` of a `wait` step, with the option in `args` or in `cmd`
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

- **GIVEN** a captured text `--js=ran = 1`, `--url=https://other.example/`, `-7531` or `--`
- **WHEN** a step has it as `$v` in `wait $v`, `fill "#field" $v`, `get text --url $v` or `click $none$v` with `none` empty, or as `${raw:v}` at the start of the code of a `js` step or alone behind `wait --js`
- **THEN** the step fails with `valueReadAsOption`, and nothing of it is sent
- **AND** the message has the argument as it was written, and nothing of the captured text

##### Example: after two dashes, and where it is no option

- **GIVEN** the captured text `-5`
- **WHEN** a script has `{"cmd":"fill","args":["--","#field","$v"]}`, `{"cmd":"js","args":["$v * 2"]}` and `{"cmd":"get text","args":["--url=$v"]}`
- **THEN** all three are dispatched with the text in its place

##### Example: two dashes with a target of the script

- **GIVEN** `exec --window-id 7` and a step `fill` with `--`, `#field` and `-5`
- **WHEN** it runs as a command
- **THEN** the command is `fill --window-id 7 -- #field -5`

##### Example: a text that is spelled like a target flag

- **GIVEN** `exec --url plaud` and a step `fill` with `--`, `#field` and `--url`, or the same with `fill --` as its command
- **WHEN** it runs as a command
- **THEN** the command is `fill --url plaud -- #field --url`, which writes the text `--url` in the tab that matches `plaud`

---
### Requirement: Conditional step execution via `if:` expressions

A step with an `if:` expression SHALL be skipped when the expression evaluates to false. The expression language SHALL support exactly three operators and no boolean combinators, parentheses, arithmetic, or function calls:

| Form | Example | True when |
|---|---|---|
| `$var contains "<literal>"` | `$url contains "plaud"` | `$var` string contains the literal as a substring |
| `$var equals "<literal>"` | `$title equals "Dashboard"` | `$var` string equals the literal exactly |
| `$var exists` | `$token exists` | `$var` is bound and non-empty |

Skipped steps SHALL appear in the result array with `"status": "skipped"` and a `reason` field of `"if:false"`. Malformed expressions SHALL fail with `invalidCondition`.

A condition SHALL be worked out when its step is reached, with the values captured by then, and so SHALL the value of a `$name` in an argument. When a step captures into a name again, the steps behind it get the new value, also where two steps have the same condition. The same holds for a script with a name (capability `script-library`).

#### Scenario: if:true executes step

- **WHEN** a prior step bound `$url` to `"https://plaud.ai/..."`
- **AND** the current step is `{"cmd": "click", "args": ["button.upload"], "if": "$url contains \"plaud\""}`
- **THEN** the step SHALL execute normally

#### Scenario: if:false skips step

- **WHEN** `$url` equals `"https://example.com"`
- **AND** the current step is `{"cmd": "click", "args": ["button.upload"], "if": "$url contains \"plaud\""}`
- **THEN** the step SHALL NOT execute
- **AND** the result entry SHALL be `{"step": N, "status": "skipped", "reason": "if:false"}`

#### Scenario: boolean combinators are rejected

- **WHEN** an expression contains `and`, `or`, `&&`, `||`, `!`, or parentheses
- **THEN** evaluation SHALL fail with `{"error":{"code":"invalidCondition","message":"..."}}` before executing the step

#### Scenario: a value that changes during the run

- **WHEN** a script captures into one name twice, and a step behind each capture has the same condition on it
- **THEN** each of these steps SHALL be decided by the value of its moment

##### Example: one condition at two steps

- **GIVEN** a page whose address is `one` at step 0 and `two` at step 2
- **WHEN** `exec` without the daemon, or `script run`, runs these steps
- **THEN** each has the status in the table, and step 4 gets the code `"two"`

| Step | `cmd` and `args` | `var` | `if` | Status |
| ---- | ---------------- | ----- | ---- | ------ |
| 0 | `get url` | `v` | none | ok |
| 1 | `get title` | none | `$v equals "one"` | ok |
| 2 | `get url` | `v` | none | ok |
| 3 | `get title` | none | `$v equals "one"` | skipped |
| 4 | `js` with `$v` | none | none | ok |

---
### Requirement: Error handling and abort semantics

Each step SHALL have an `onError` mode of either `"abort"` (default) or `"continue"`. When a step fails and its mode is `"abort"`, the command SHALL stop execution, emit the partial result array (ending at the failed step), and exit non-zero. When a step fails and its mode is `"continue"`, the command SHALL record the error in the result array and proceed to the next step, unless a check of the step ends the run (Requirement: Checks of a step). The invocation exit code SHALL be non-zero when the result array contains any step with `"status": "error"`, regardless of mode.

#### Scenario: default abort on first error

- **WHEN** a 5-step script has a failure at step 2 with default `onError`
- **THEN** the result array SHALL contain 3 entries (steps 0, 1, 2)
- **AND** step 2's entry SHALL have `"status": "error"`
- **AND** the command SHALL exit non-zero

#### Scenario: continue on failure

- **WHEN** a 5-step script has `onError: "continue"` on step 2 and step 2 fails
- **THEN** the result array SHALL contain 5 entries
- **AND** step 2's entry SHALL have `"status": "error"`
- **AND** steps 3 and 4 SHALL have executed normally
- **AND** the command SHALL exit non-zero because any error produces non-zero exit

##### Example: what the result array has

| `onError` of the third of five steps, which fails | Statuses in the array | Steps that ran |
| ----- | ----- | ----- |
| not given | ok, ok, error | 3 |
| `continue` | ok, ok, error, ok, ok | 5 |


<!-- @trace
source: script-exec-command
updated: 2026-04-25
code:
-->

---
### Requirement: Shared target resolution

The `exec` command SHALL accept the standard TargetOptions flags. Ten of them are *target flags*, a closed list: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window`, `--window-id`, `--tab-in-window`, `--document`, `--tab` and `--profile`. `--first-match` and `--mark-tab` are not target flags and do not replace the exec-level target. When a step includes any target flag in front of the first `--` it may have, in `args` or in `cmd`, written as `--window 2` or as `--window=2` (`--profile` included), that step SHALL resolve using only its own target flags, which replace the exec-level ones for that step on both paths, and that resolution SHALL NOT replace the exec-level one. The replacement is whole: an exec-level `--profile` does not restrict a step that names a target flag of its own, unless a preferred profile is set (capability `preferred-profile`, #554). A step that carries `--first-match` and no target flag keeps the exec-level target and is not run in-process (see Requirement: Daemon-routed execution when available), so its own `--first-match` is honoured. A multi-match `--url` at `exec` level SHALL fail closed on an ambiguous match unless `--first-match` is supplied, as the ambiguous-window-match rules say for other commands (the warning those rules write to stderr is not written on the daemon path, #220); ambiguity and `--first-match` SHALL be decided at each resolution of the exec-level target.

On the daemon path, the exec-level target SHALL be resolved when the first dispatched step needs it, not before the run (the tab-ownership marker, `--mark-tab`, is the one exception: it reads and rewrites the target's title before the first step and, in ephemeral mode, again when the run ends, and it resolves the target within `--profile` like everything else): a step skipped by `if:`, a `documents` step, and a step whose command cannot run in-process SHALL NOT trigger a resolution, and a step whose command cannot run in-process SHALL fail before any resolution. A successful resolution SHALL be reused by a later step only if the exec-level target is a URL pattern (`--url`, `--url-exact`, `--url-endswith`, or `--url-regex`, with or without `--profile`), and a check made immediately before that step, in one AppleScript, confirms that the resolved window and tab position still shows the address, whole and character for character, that the tab showed when it was resolved; that condition does not oblige reuse: a resolution that carries no window identity (an enumeration without window ids) is never reused and every step resolves afresh. This is a closed list; no other target form SHALL be reused on the grounds that it resembles one. Any other address SHALL make the check fail, also one the pattern accepts, and also when a step of the script itself opened it; the target is then resolved afresh, which reports an ambiguous match when more than one tab matches. With `--first-match` it takes the first match instead, which can be another tab. When the tab it takes shows another address than the tab found before it in the run, one note on stderr SHALL say that it can be another tab and name both by window id and tab, without an address, also when the position is the same. A tab that only moved SHALL NOT be reported, and nothing SHALL be reported without `--first-match`. The check compares the address, not the tab: a tab with the same address in that position is not told from the resolved one (#188). Every other exec-level target form — `--document N`, `--tab N`, `--window N`, `--window N --tab-in-window M`, `--window-id W`, `--window-id W --tab-in-window M`, `--profile` alone, and no target flag — SHALL be resolved afresh for every step. An exec-level `--window N` (with or without `--tab-in-window M`, with or without `--profile`) SHALL first be resolved to its window id once, after the script has been parsed and its step limit checked and before it is routed to either path (see document-targeting, "Window number resolved to its id at command start"), when some step names no target flag of its own and is not a `documents` step without a check, or the tab-ownership marker is requested; every step on both paths SHALL then receive it as `--window-id W` (with the same `--tab-in-window M` and `--profile`), and resolving it afresh SHALL NOT count windows again. When the id cannot be read at that point (the cases document-targeting lists as keeping the position), the steps SHALL receive `--window N` unchanged. Under `--profile`, an enumeration that times out or fails at that point is not one of those cases: it SHALL be `exec`'s own error, no step SHALL run and no per-step result SHALL be printed; a cancellation SHALL stop the command the same way. On the daemon path, one more attempt SHALL be made for a `--window N` that arrived unchanged, and every later step of that request SHALL use what that attempt returned: when the request wraps the run in the tab-ownership marker, the attempt SHALL be made before the title is read, the wrap, every step and the unwrap SHALL address the window id that it returned; when the id could not be read again either, nothing SHALL be marked (tab-ownership-marker, "Ephemeral marker default") and every step SHALL address the position; and an attempt that raises an error SHALL fail the request as a whole, before any title is read; otherwise the first step that needs the exec-level target SHALL make it, and an attempt that raises an error (under `--profile`, an enumeration that times out or fails) SHALL be that step's error and SHALL NOT be recorded as the request's answer, so the next step that needs the exec-level target makes the attempt again. On the step-by-step path, each step is a command of its own that reads `--window N` again at its own start, pins for itself and writes its own note if it cannot; so after a failed read, two steps can pin to different windows if a window is raised between them (the between-two-commands limit, not fixed here). When `exec` could not read the id, runs the script step by step, and the window of the exec-level target is looked up more than once, it SHALL write one line before the first step that says so, why the id can be missing, that `--window-id` names one window for all steps, and which command shows the ids (#563). A step without a target flag of its own looks it up once for its command and once for each check it has (`before`, `after`), which is a command of its own (#493); the command alone looks it up for none when it is `documents`, a `wait` with neither `--js` nor `--for-url`, or one that `exec` does not run. The steps are counted as the script is written, so one with an `if` counts also when it does not run. That line SHALL NOT say that the steps cannot read the id, because they may, nor that they act in different windows, but that they can. An exec-level `--window-id W` that arrives with the record of the `--window N` it was read from, under `--profile`, SHALL be checked against the profile by the daemon itself, once per request, at the same two points (before the marker reads the title, or at the first step that needs the target): the record is text from the client and SHALL NOT stand for that check (see document-targeting). Only a check that passes is recorded: one that fails or raises an error at a step is made again by the next step that needs the target. A request whose id belongs to another profile SHALL read nothing from that window. A step whose own target flags include `--window N` SHALL resolve it to its window id at the start of that step, on both paths, except a `documents` step, which reads no single target. If the check fails or raises any error while the request is not cancelled, the system SHALL discard the resolution and resolve afresh; when the request is cancelled, whatever error the check raised, the system SHALL propagate the cancellation without resolving. A failed resolution SHALL leave nothing to reuse.

A cancelled request SHALL start no further step. The daemon cancels an in-flight request when it shuts down, when its listener fails, and when the client of that request is gone (the persistent-daemon requirement "A request whose client is gone is cancelled"). The interpreter SHALL check before each step, on both paths, whether the request was cancelled, and in the daemon also whether its client is still there. A step run in-process SHALL check before it starts and again after its target was resolved and before its command runs, whichever way it names its target (the shared one, target flags of its own, or a `documents` step that resolves nothing), so that a resolver which finishes after the cancellation is not followed by the command; the tab-ownership marker SHALL check before it wraps the title. A child process of the subprocess path that has already been started is not interrupted. A cancellation raised by a step SHALL end the run and SHALL NOT be recorded as a step error, and `onError: continue` SHALL NOT continue past it. A script that is already running in Safari is not interrupted by this requirement.

Reuse is confined to one `exec.runScript` request: nothing resolved SHALL be carried across requests, and every reuse within a request is checked first. This is the scope in which the persistent-daemon rule against caching Safari state applies to exec. The reused resolution is held by the exec dispatcher, the caller of the resolver; the resolver itself keeps no state between calls, as the document-targeting requirement says.

The subprocess path resolves the exec-level target inside every step's own command and reuses nothing; an exec-level `--window N` reaches those commands already resolved to `--window-id W`.

#### Scenario: shared resolution across steps

- **WHEN** `safari-browser exec --url plaud --script steps.json` runs a 3-step script on the daemon path
- **AND** none of the steps include per-step target flags
- **AND** the resolved tab keeps showing the same address
- **THEN** target resolution SHALL run exactly once, at the first step
- **AND** steps 2 and 3 SHALL each be preceded by one check of the resolved tab
- **AND** all 3 steps SHALL dispatch against the same resolved window + tab pair

#### Scenario: per-step override

- **WHEN** the exec-level target is `--url plaud` but step 2's `args` include `["--window", "2"]`
- **THEN** step 2 SHALL resolve window 2 and dispatch against that target
- **AND** the first step that needs the exec-level target SHALL resolve it, and each later step that uses it SHALL be subject to the check before reuse

#### Scenario: resolved position no longer matches

- **WHEN** a daemon exec run has resolved `--url plaud` and, before the next step, the resolved position stops showing a URL that contains `plaud`: the tab navigates away, the tab closes and nothing that matches takes its place, or its window closes
- **THEN** the next step SHALL resolve `--url plaud` afresh
- **AND** SHALL report the not-found error of that resolution, or dispatch against the tab it finds

#### Scenario: a tab that takes over a matching position

- **WHEN** a daemon exec run has resolved `--url plaud` to the tab at one position, a tab closes, and the tab that moves into the position shows another address that contains `plaud`
- **THEN** the next step SHALL resolve `--url plaud` afresh and SHALL NOT dispatch against that tab because of its position

##### Example: the neighbour closes and another tab matches

- **GIVEN** `--url target.example` resolved to tab 2, which shows `https://target.example/a`
- **WHEN** tab 1 closes and the tab that is now tab 2 shows `https://target.example/b`
- **THEN** a `get url` and a `js` step fail with the ambiguous match of a fresh resolution, and no JavaScript runs in either tab

##### Example: an address that begins with the old one

- **GIVEN** `--url target.example` resolved to a tab that shows `https://target.example/`
- **WHEN** the tab now in that position shows `https://target.example/b`, and another tab matches too
- **THEN** the next step fails with the ambiguous match

#### Scenario: the resolved tab shows another address

- **WHEN** the resolved tab opens another page whose address the pattern accepts too, by a step of the script or by a person
- **THEN** the next step SHALL resolve the target afresh, and later steps SHALL be checked against the new address

##### Example: a click opened another page of the site

- **GIVEN** `--url target.example` resolved to a tab that shows `https://target.example/a`
- **WHEN** the tab shows `https://target.example/b` before the second of three steps
- **THEN** the second and third step run in that tab, after one more resolution, for `--url` and for `--url-regex`

##### Example: --first-match takes another tab

- **GIVEN** `--url target.example --first-match` resolved to tab 2 of window id 101, which shows `https://target.example/a`
- **WHEN** that tab is gone, and the first match is now tab 2 of the same window with `https://target.example/b`, or tab 3 of window id 102 with `https://target.example/c`
- **THEN** the next step runs there, and one note on stderr names the new tab and tab 2 of window id 101, and no address; the step after it prints no further note

##### Example: a tab that only moved

- **GIVEN** the same target
- **WHEN** a tab to its left closes and it is now tab 1, with the same address
- **THEN** the next step runs in it and prints no note, with and without `--first-match`

#### Scenario: a tab with the same address in the position is not detected

- **WHEN** a tab closes and the tab that moves into the resolved position shows the same address
- **THEN** the check SHALL pass; closing or moving a tab is not itself detected

##### Example: two tabs with one address

- **GIVEN** `--url target.example` resolved to tab 2, which shows `https://target.example/a`
- **WHEN** tab 1 closes and the tab that is now tab 2 shows `https://target.example/a` as well
- **THEN** the next step uses tab 2 without a further resolution

#### Scenario: check fails with an unrecognised error

- **WHEN** the check before reuse raises an AppleScript error whose message carries no numeric code
- **THEN** the system SHALL treat the check as failed and resolve afresh rather than fail the step

#### Scenario: a failed resolution is not reused

- **WHEN** a daemon exec run resolved `--url target` to one tab, a later step found no matching tab, and before the step after that the tab matches again while a second tab also matches
- **THEN** that step SHALL resolve afresh and report the ambiguous match
- **AND** SHALL NOT dispatch against the tab resolved before the failure

#### Scenario: a cancelled request runs nothing more

- **WHEN** a daemon exec run of five steps, every one with `onError: continue`, is cancelled while its first step is resolving the exec-level target, and the steps after it are a `documents` step, a step with a `--url` of its own, a step with a `--document` of its own, and a step that uses the exec-level target
- **THEN** the run SHALL end by propagating the cancellation, not with a result array in which a step failed
- **AND** no step after the cancellation SHALL resolve a target or issue its command
- **AND** a step whose own target was resolved by a resolver that finished after the cancellation SHALL NOT issue its command

#### Scenario: a skipped or non-resolving step triggers no resolution

- **WHEN** a daemon exec run has `--url plaud`, one step is skipped by `if:`, and another is a `documents` step
- **THEN** neither step SHALL resolve the exec-level target, whether or not `plaud` is shown by any tab

#### Scenario: `--first-match` is decided at each resolution

- **WHEN** a daemon exec run has `--url plaud --first-match`, several tabs match, and 3 steps dispatch while the resolved position keeps showing the same address
- **THEN** the first match in window and tab order SHALL be resolved once, at the first step
- **AND** steps 2 and 3 SHALL reuse it after the check

#### Scenario: position-based targets resolve every step

- **WHEN** a daemon exec run's exec-level target is `--document 2`, `--window 1`, or `--profile Work` alone, and 3 steps dispatch
- **THEN** the target SHALL be resolved for each of the 3 steps
- **AND** no check before reuse SHALL be made

#### Scenario: exec-level window number is resolved to its id once per run

- **WHEN** `safari-browser exec --window 2` runs a 3-step script on either path
- **AND** window 2 has id 4711 when the run starts
- **THEN** the id of window 2 SHALL be read once, before the first step
- **AND** every step SHALL target `window id 4711`, and no step SHALL name `window 2`
- **AND** a window raised to position 2 between steps SHALL NOT receive any step

#### Scenario: exec-level window number with a script that cannot run

- **WHEN** `safari-browser exec --window 2` is given a script that is not valid JSON, or has more steps than `--max-steps`
- **THEN** the command fails with the script's error and no AppleScript is sent

#### Scenario: exec-level window number whose id cannot be read

- **WHEN** `safari-browser exec --window 9` runs a script and Safari has fewer than 9 windows
- **THEN** every step SHALL receive `--window 9` unchanged and fail with the document-not-found error it reports today

#### Scenario: exec-level window number under a profile when the windows cannot be listed

- **WHEN** `safari-browser exec --window 1 --profile Work` runs a script in which some step uses the exec-level target, and the enumeration that reads the id times out
- **THEN** `exec` SHALL fail with that timeout after one enumeration
- **AND** no step SHALL run, on either path, and no per-step result SHALL be printed

#### Scenario: a daemon attempt that raises an error is not recorded

- **WHEN** the daemon runs a three-step script without the tab-ownership marker whose target arrives as `--window 1 --profile Work`, and the enumeration of the first step's attempt times out while later enumerations answer
- **THEN** the first step SHALL fail with that timeout
- **AND** the second step SHALL make the attempt again, and the third step SHALL use the window id that attempt returned without another enumeration

#### Scenario: The client of the request goes away

- **WHEN** a script runs in the daemon and its client closes the connection while a step runs
- **THEN** the script that is running in Safari ends as it would have, the step it belongs to sends no further script except one that puts the page back as it was, such as the removal of the slot that held its result, and no further step starts, also after a step with `onError: continue`

##### Example: the client closes during the first of three steps

- **GIVEN** a script of three steps in the daemon, the first with `onError: continue`
- **WHEN** the client closes its connection while the first step runs
- **THEN** only the first step has started when the run ends

##### Example: a step of two scripts

- **GIVEN** a step that sends two scripts, the first of which takes a second
- **WHEN** the client closes its connection while the first one runs
- **THEN** the first one ends with its result, and the second one is not sent

#### Scenario: exec cannot read the id of its window

- **WHEN** `exec --window 2` cannot read the id of window 2, and the script runs step by step
- **THEN** every step gets `--window 2`, and looks for the window itself

##### Example: two steps

- **GIVEN** `exec --window 2` whose read of the id does not answer
- **WHEN** two steps use the target of `exec`, with no daemon or with one that declined the script
- **THEN** `exec` writes one line that each step that uses it, and each check of a step, looks up which window is number 2, and names `--window-id` and `documents --json`
- **AND** it writes nothing when one step uses that target, when the other step names a window of its own, waits for a time (`wait 1000`, `wait --jitter cauchy`), is `documents`, or is a command that `exec` does not run (`screenshot`), also when the arguments are written in `cmd`, or when the daemon ran the script
- **AND** it writes the line when that other step is `documents` or `wait 1000` and has a `before` or an `after`, and when there is one step with a check

---
### Requirement: Default max-steps cap

The command SHALL enforce a default maximum of 1000 steps per invocation. A `--max-steps <N>` flag SHALL override the default for any positive integer N. Exceeding the cap SHALL be detected at parse time and produce error code `maxStepsExceeded` without executing any steps.

#### Scenario: default cap triggers

- **WHEN** a script contains 1001 steps and no `--max-steps` override
- **THEN** parsing SHALL fail with `{"error":{"code":"maxStepsExceeded","message":"1001 steps exceeds default cap of 1000"}}`
- **AND** no steps SHALL execute

#### Scenario: override allows larger scripts

- **WHEN** `--max-steps 5000` is passed and the script has 3000 steps
- **THEN** execution SHALL proceed normally


<!-- @trace
source: script-exec-command
updated: 2026-04-25
code:
-->

---
### Requirement: Exec emits a structured result array

Upon completion (successful, aborted, or with continued errors), the command SHALL write a single JSON array to stdout. Each element SHALL be an object with:

- `step`: integer (0-indexed position in the input script)
- `status`: string `"ok"` | `"error"` | `"skipped"`
- `value`: present only for `"ok"` — string result of the step
- `var`: present only when the step declared a binding — the variable name
- `reason`: present only for `"skipped"` — skip explanation
- `error`: present only for `"error"` — object with `code` and `message` matching the standard top-level error shape

The array SHALL be the only stdout content. Non-result diagnostics (daemon fallback warnings, multi-match warnings) SHALL go to stderr.

#### Scenario: successful 3-step run

- **WHEN** three steps all succeed with step 1 binding `var: "url"`
- **THEN** stdout SHALL contain one JSON array with three elements, each `"status": "ok"`, element 1 having `"var": "url"`

#### Scenario: aborted run ends at failure

- **WHEN** step 2 of a 5-step script fails with default `abort`
- **THEN** stdout SHALL contain a 3-element array (steps 0, 1, 2)
- **AND** element 2's `status` SHALL be `"error"` with populated `error.code` and `error.message`


<!-- @trace
source: script-exec-command
updated: 2026-04-25
code:
-->

---
### Requirement: Daemon-routed execution when available

When command pacing is disabled, no step has `"pacing": "cauchy"` (see `command-pacing`) and a daemon is detected per the standard daemon opt-in rules (see `persistent-daemon` capability), the `exec` command SHALL open one daemon connection, send a single `exec.runScript` request containing the full step array plus the exec-level target arguments, and receive the result array. When the daemon is unavailable, its handshake does not announce the `sourceForm` capability (requirement "Client requires a capability before sending a request that needs it" of `persistent-daemon`: a daemon that predates the structured window enumeration would run the steps with its old one), the code of a `js` step has a `$name` or `${raw:name}` and the handshake does not announce `valuesInCode` (an older daemon would insert the text of a page as code; every daemon that announces it announces `sourceForm` as well, so the client asks for it alone), or a step cannot run in-process, the command SHALL execute through the subprocess path: every step runs as its own command, which resolves the exec-level target itself and rides the daemon when the daemon opt-in is active. That command SHALL be the program file that runs, by its path, whatever name it was called by (#289). One kind of step is an exception: a plain delay, which `exec` can perform itself (requirement "Local fixed-duration waits" of `wait`).

A step can run in-process only when its command is in the in-process set and, once its target flags are removed, its arguments have one of the following shapes (a closed list of shapes; no other shape is run in-process on the ground that it resembles one): for `js`, exactly one argument, the code, which does not start with `-`; for `documents`, no argument or only `--json`; for `get url`, `get title`, `get text` and `get source`, no argument; for `click`, `storage local get`, `storage local remove`, `storage session get` and `storage session remove`, exactly one argument that does not start with `-`; for `press`, the same, and the key SHALL have a name, that is some character of it is not `+` (an empty key or one made only of `+` is reported by the CLI command's own error, so a child process runs it); for `fill`, `type`, `storage local set` and `storage session set`, exactly two arguments, neither starting with `-`; for `storage local clear` and `storage session clear`, no argument. `wait` and `snapshot` are never run in-process, whatever their arguments: a script that has one runs as one child process per step, but for a plain delay. A target flag needs a value that does not start with `-`: a child's parser reads `--url --first-match` as a flag with no value, while the in-process dispatcher would take `--first-match` for the value. A step with a step-level `--first-match` and no target flag of its own is not run in-process either, because the in-process dispatcher would drop it. A step with a `before`, an `after` or a `dialog` is not run in-process either ("Checks of a step", "A dialog of a step"), because an older daemon does not know them. The client SHALL send a script to the daemon only when every step can run in-process, judged on the arguments as written in the script: a step with an argument that begins with a variable reference (`$name`) has no shape until it runs, because what it begins with is not known, so it is not sent to the daemon; `${raw:name}` at the start of the code of a `js` step counts as such a reference; a reference after the first character of an argument cannot change its shape and does not count, except in the key of a `press`, whose shape (whether it has a name) depends on every character: a `press` step with a reference anywhere in its key is not sent to the daemon either (`+$k` becomes nameless when `$k` is empty). The in-process dispatcher SHALL refuse a step whose command it supports but whose arguments are not one of these shapes — a `js` step with no code included — with `unsupportedArguments`, before it resolves anything; a step whose command is outside the in-process set keeps `unsupportedInExec`. A `js` step whose code starts with `-` is run by a child, where the CLI parser reads it as an option (`safari-browser js -1` fails as an unknown option; other text that is a real option is taken as that option); in-process it used to run. A `documents` step run by a child process SHALL be run with `--json`, so that it returns the same JSON rows (`[]` when there are none) as in-process. An in-process `get text` SHALL read the page's `innerText`, in chunks for a large page, when the native text is empty, as the CLI command does.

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
- **THEN** the client SHALL NOT send it to the daemon; every step runs as its own command, but for a plain delay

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
- **THEN** each step that runs as a command runs the same program file as `exec`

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


<!-- @trace
source: idd-654-fix1
updated: 2027-01-02
code:
  - CLAUDE.md
  - Tests/benchmark-performance-test.py
  - docs/performance.md
  - scripts/benchmark-performance.py
  - Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift
-->

---
### Requirement: Phase 1 command coverage

The initial implementation SHALL support dispatching at minimum the same command set covered by `persistent-daemon` Phase 1: `click`, `fill`, `type`, `press`, `js`, `documents`, `get url`, `get title`, `wait`, `storage`, and `snapshot`. Commands outside this set SHALL return error code `unsupportedInExec` when used as a step's `cmd`. The set SHALL expand in follow-up changes; additions SHALL be tracked as tasks and verified against this requirement's scenario.

#### Scenario: Phase 1 command dispatches

- **WHEN** a step is `{"cmd": "get url"}`
- **THEN** the step SHALL execute successfully against the resolved target

#### Scenario: unsupported command rejected

- **WHEN** a step is `{"cmd": "screenshot", "args": ["/tmp/out.png"]}` during initial rollout
- **THEN** the step SHALL fail with `{"error":{"code":"unsupportedInExec","message":"command 'screenshot' is not yet available in exec scripts"}}`

---
### Requirement: `js` step result semantics match the CLI

A `js` step SHALL give the same result as the `js` command for the same code, on both paths: its value, its error, or nothing and a note when the code took the page to another address. A step SHALL say on stderr what the command says there. Three known differences of the requirement "Daemon-routed execution when available" stay: the form of an error, the warning about the first of several matches, and the tab-ownership marker, which is around the whole run in the daemon. A fourth is the time that code may take: after 30 seconds the command ends with an error, and a step in the daemon has its value when the code ends within the limit of the request. The daemon path settles the target before the step. When Safari does not say which tab of a window is the current one, the step SHALL go on or stop as the command does: it goes on in that window when the target was a position or a profile, and stops before the code is sent when it was the id of the window. The id that `exec` read for its own `--window <n>` is such an id: the step stops there, where `js --window <n>` alone goes on. A step that the daemon runs, or `script run` because it has a secret, SHALL NOT write the note that window `<n>` is looked up at each step, whether the number is its own or that of the run: it is looked up once. When the id of the window of the run could not be read when it started, and not by the first step that needs it either, the daemon says so once for the run, and `script run` when it starts. (A step that is a process of its own is the command, with what the command says.) The warning about the old flag `--tab` SHALL come to the stderr of the caller, not to that of the daemon. When its tab is gone by the time the code is sent, the error SHALL name the tab as it was given, and SHALL NOT list the other tabs. The two SHALL run the code through the same function, so that the agreement does not depend on two pieces of code that have to be kept alike (#283). An expression gives its value. Code of several statements is the body of a function: it SHALL need an explicit `return` to give a value, a bare expression at its end gives `undefined`, and what it declares (`var`, `let`, `const`, `function`, `class`) belongs to the code and not to the page. Code that throws, and code that does not parse, SHALL fail the step with the message of the command. A result that is too long for one answer is read in chunks. The newlines at the ends of a result are lost, as in the output of a process, and nothing else of it.

Safari itself runs a bare script as a program: measured in Safari 27.4 on 2026-12-25, `return 5` gave nothing and no error, `{ let z = 2; z + 3 }` gave 5, and `arguments` was not defined (#244). Until then the daemon path sent the code like that, so a step with a `return` had an empty value there and no error.

The options `--file`, `--large` and `--output` of the command are not run in-process at all (#220): a `js` step that has them is run by a child, where the command honours them.

#### Scenario: multi-statement snippet needs `return` on both surfaces

- **WHEN** a step is `{"cmd": "js", "args": ["var a = 2; a + 3"], "var": "sum"}`
- **THEN** `$sum` SHALL be `undefined`
- **AND** `safari-browser js "var a = 2; a + 3"` SHALL also yield `undefined`

#### Scenario: explicit return yields the value on both surfaces

- **WHEN** a step is `{"cmd": "js", "args": ["var a = 2; return a + 3"], "var": "sum"}`
- **THEN** `$sum` SHALL be `5`
- **AND** `safari-browser js "var a = 2; return a + 3"` SHALL also yield `5`

#### Scenario: one answer for the same code

- **WHEN** a step with some code runs in the daemon, and the same step runs as a process of its own
- **THEN** both have the same value, or both fail for the same reason, and say the same on stderr, but for the known differences that the requirement names

##### Example: values

| code | value |
| --- | --- |
| `return 5` | `5` |
| `{ let z = 2; z + 3 }` | `undefined` |
| `typeof arguments` | `object` |
| `'  two  '` | the same text, with its spaces |
| `'A'), ('B'` | `A` |
| `'\nx\n\n'` | `x`, without the newlines at its ends |
| `'x'.repeat(300000)` | 300,000 times `x` |

##### Example: a window whose number was read once for the run

- **GIVEN** `exec --window 2` whose steps get the id 102 for it, and a window whose current tab Safari does not say
- **WHEN** a step runs `js 1`
- **THEN** it fails, the error names `window 2 (window id 102 at command start)`, and no code is sent
- **AND** `js --window 2 1` gives `1`

##### Example: a step with a secret whose window cannot be read

- **GIVEN** a run with `--window 2` whose id could not be read, and a `js` step with a secret
- **WHEN** the step runs
- **THEN** its code is sent once, and nothing says that the window is looked up at each step

##### Example: a step with an old flag

- **WHEN** a `js` step with `--tab 1` runs in the daemon
- **THEN** the warning about `--tab` is with the caller, and the daemon writes nothing to its stderr

##### Example: code that fails

- **GIVEN** the codes `throw new Error('no')`, `nothingOfThatName`, `a b` and `await 1`
- **WHEN** each is a step
- **THEN** the first two fail with `JavaScript error: ` and what was thrown, and the other two with `JavaScript syntax error`, on both paths

##### Example: a hidden page

- **GIVEN** a page that answers `hidden` when it is asked for its visibility
- **WHEN** `1 + 1` is a step in the daemon
- **THEN** its value is `2`, and stderr has the one warning of `page-visibility`

##### Example: a tab that is gone

- **GIVEN** the target `--document 53`, whose tab closes after the target was settled and before the code is sent
- **WHEN** `1` is a step in the daemon
- **THEN** the step fails with an error that names `document 53`, and with no tab of another window

##### Example: a window whose current tab cannot be read

- **GIVEN** a Safari that does not answer which tab of a window is the current one
- **WHEN** `1` is a step in the daemon with `--window 2` or `--profile Work`, or with `--window-id 102 --profile Work`
- **THEN** the first two run the code in that window, and stderr has no note about the window
- **AND** the last one sends no code and fails with an error that names window id 102 and the profile

##### Example: another tab of several

- **GIVEN** a step with a secret, which `script run` runs in its own process, and `--first-match` with a pattern that several tabs match
- **WHEN** the tab that was taken leaves the pattern before the code is sent, and another one is taken
- **THEN** stderr names the second tab as well, as the command does

##### Example: a variable of the code

- **GIVEN** the code `var mine = 1; window.shared = 2; return mine`
- **WHEN** it runs as a step in the daemon
- **THEN** the page has `shared` and no `mine`

##### Example: code that takes the page elsewhere

- **GIVEN** the code `location.href = '/done'`
- **WHEN** it is a step
- **THEN** its value is empty, and stderr says that the code navigated the page and where it is now

---
### Requirement: Exec request context
Daemon exec SHALL use its request-local cached AppleScript runner directly without opening a nested daemon connection. Dialog warning flags and cached probe results MUST NOT carry across requests.

#### Scenario: Two scripts encounter the same dialog
- **WHEN** two consecutive exec requests each read a title behind a dialog
- **THEN** both requests return a diagnostic warning and retain successful title results.

---
### Requirement: Exec subprocess stderr delivery
The subprocess dispatcher SHALL drain stdout and stderr concurrently. It SHALL forward stderr for successful and failed steps without inserting diagnostics into stdout JSON values. The `message` of a failed step SHALL be made of the stderr of its command without the lines at its front that begin with `note: ` or `[daemon fallback: `, which say what happened on the way and not what failed (#377, #379); those lines SHALL still go to stderr. When what is left begins with `Error: `, the message SHALL be what follows that: for an error that the daemon can have as well, that is what the daemon says of it (#244). Otherwise, and when nothing follows it, the message SHALL be `AppleScript error: ` and then what is left. The code SHALL be `appleScriptFailed` in each case. Nothing behind the first other line SHALL be left out, and a stderr of nothing but such lines SHALL be in the message as it is. When the command wrote nothing to stderr, the message SHALL be `AppleScript error: ` and what it wrote to stdout, as it is. Any other line in front of the error, such as a `warning: `, stays in the message.

#### Scenario: The message of a failed step
- **WHEN** the command of a step writes a note and then fails
- **THEN** the message of the step does not have the note.

##### Example: what the message is

| stderr of the command | Message |
| --------------------- | ------- |
| `Error: AppleScript error: JavaScript error: boom` | `AppleScript error: JavaScript error: boom` |
| `Error: ` and the text of an element that is not there | that text |
| the note about `--window 2`, then `Error: no window` | `no window` |
| `[daemon fallback: …]`, the note, `[daemon fallback: …]`, `Error: no window`, `note: of the page` | `no window` and `note: of the page` |
| `Error: no window`, then the note | `no window` and the note |
| the note alone | `AppleScript error: ` and the note |
| `Error: ` with nothing behind it | `AppleScript error: Error:` |
| `warning: --first-match resolved`, then the note, then `Error: no window` | `AppleScript error: ` and all three lines |
| nothing, and `not marked` on stdout | `AppleScript error: not marked` |
| nothing, and `Error: of the page` on stdout | `AppleScript error: Error: of the page` |

#### Scenario: Both pipes exceed capacity
- **WHEN** a subprocess writes more than 128 KiB to both stdout and stderr before exiting
- **THEN** dispatch completes and preserves all output without waiting for an undrained pipe.

---
### Requirement: Exec unknown outcomes are not replayed
Exec SHALL NOT rerun a transmitted script after losing its response or receiving an invalid result payload.

#### Scenario: Missing result after transmission
- **WHEN** the daemon response lacks the expected results payload
- **THEN** exec reports an unknown outcome instead of rerunning steps locally.

---
### Requirement: `--profile` on the daemon path applies to target resolution and to `documents`

On the daemon path, an exec-level `--profile` SHALL restrict the resolution of the exec-level target to windows of that profile, so that a target that exists only in another profile is not found, SHALL restrict the result of a `documents` step to that profile, as `documents --profile` does, and SHALL restrict the tab-ownership marker's own resolution likewise (the marker takes only the exec-level profile; a step's flags never reach it). A step-level `--profile` SHALL restrict that step's own resolution; a step that names a target flag of its own is resolved by those flags alone, so an exec-level `--profile` does not restrict it (see Requirement: Shared target resolution). Before this requirement the flag was parsed on the daemon path and not applied.

#### Scenario: the profile restricts the shared target

- **WHEN** a daemon exec run has `--url plaud --profile Work` and the only tab matching `plaud` is in a window of another profile
- **THEN** the step SHALL fail with the not-found error of that resolution

#### Scenario: a step's own profile restricts that step

- **WHEN** a step of a daemon exec run carries `--url plaud --profile Work` and the only tab matching `plaud` is in a window of another profile
- **THEN** that step SHALL fail with the not-found error of its resolution

#### Scenario: an exec-level profile does not reach a step that names its own target

- **WHEN** a daemon exec run has `--profile Work` and a step carries `--url plaud` of its own, and the only tab matching `plaud` is in a window of another profile
- **THEN** that step SHALL resolve by its own `--url` alone and SHALL find that tab
- **AND** the same holds on the subprocess path

#### Scenario: the tab marker stays within the profile

- **WHEN** a daemon exec run has `--url plaud --profile Work --mark-tab` and no window of the `Work` profile shows `plaud`
- **THEN** the run SHALL fail with the not-found error before any tab title is read or written

#### Scenario: the profile restricts `documents`

- **WHEN** a daemon exec run has `--profile Work` and contains a `documents` step, and Safari has windows of profiles `Work` and `Home`
- **THEN** the step result SHALL list only the tabs of the `Work` profile

---
### Requirement: Checks of a step

A step SHALL accept `before` and `after`, each an object with `js` and `equals`, both text, and `after` also with `within`, a whole number of milliseconds from 0 to 600000, 5000 if it is left out (#493). The code SHALL run as a `js` step with the target of the step: with the target flags of the step and its `--first-match`, in whichever way they are written, and with the target of the run where the step names none. The target is looked up at each question, as each step looks it up: when the step itself makes another tab or window the one that these flags name, `after` asks there. Flags that name one tab whatever happens are `--window-id` with `--tab-in-window`, or a `--url` that only one tab matches. So does a check of a `documents` step, which has no tab itself. What the code gives SHALL be `equals`, byte for byte, apart from line breaks at the ends of both, which the value of a step does not have either; two spellings of an accented letter are two texts. `js` prints nothing also when another page came while the code ran, so when `equals` is empty, nothing SHALL be the answer twice in a row before it counts. References are values in both, as in the arguments of a step. A `before` that does not hold SHALL end the run before the step runs, with the error `checkFailed`. An `after` SHALL be asked again by the CLI, a quarter of a second after each answer, until it holds or its time is over, because a timer inside of the page runs slowly in a tab that nobody sees; then the run SHALL end with the error `readBackFailed`, whose message says that the step did run. A check that cannot be asked, because a name in it has no value or stands where no value can stand, holds no more than one that fails: it SHALL end the run at once, with the same two errors. All of them SHALL end the run whatever `onError` says. `onError: continue` is about the error of the step, and not about what the next step needs: when a step with `after` fails, also before its command ran, `after` SHALL be asked, and when it does not hold, the run SHALL end with `readBackFailed`, whose message has the error of the step as well; when it holds, the error of the step is recorded and the run goes on. With `abort` a step that fails ends the run, and nothing is asked. With command pacing each question waits as any `js` command does. Without a check a step runs as before. A script with a check SHALL NOT be sent to the daemon as a whole, because an older one does not know it.

#### Scenario: A step with a check

- **WHEN** a step that changes something has `before` and `after`
- **THEN** it runs only on the page it was written for, and the next step only after the change is there

##### Example: what runs

| `before` gives | `after` gives | Runs | Error |
| -------------- | ------------- | ---- | ----- |
| what it should | first something else, then what it should | the step and the next one | none |
| something else | not asked | nothing more | `checkFailed`, also with `onError: "continue"` |
| what it should | something else until the time is over | the step, and nothing after it | `readBackFailed` |

##### Example: a step that fails

| `onError` | The step | `after` gives | Runs | Error |
| --------- | -------- | ------------- | ---- | ----- |
| `continue` | fails | what it should | the next step | that of the step |
| `continue` | fails | something else until the time is over | nothing after it | `readBackFailed` |
| `continue` | is not run, because a name in its arguments has no value | something else until the time is over | nothing after it | `readBackFailed` |
| `abort` | fails | not asked | nothing after it | that of the step |

##### Example: a step that fails before its words have their values

- **GIVEN** a step `fill --url $u #f $gone` with `onError` `continue` and an `after`, `$u` with the value `y`, and `$gone` without one
- **WHEN** the step fails
- **THEN** `after` is asked in the tab of `--url y`; when it is `$u` that has no value, `after` cannot be asked and the run ends

##### Example: the tab of the step

| Target of the run | Step | The check asks with |
| ----------------- | ---- | ------------------- |
| `--url x` | `click #save --first-match` | `--first-match --url x` |
| `--url x` | `click #save --url=y` | `--url y` |
| `--url x` | `click --window-id 7`, all in `cmd` | `--window-id 7` |
| `--url x` | `fill -- #f --url`, where `--url` is the text | `--url x` |
| `--window 2` | `documents` | the window that was second when the run began |
| `--url x` | `documents --profile Work` | `--profile Work` |

##### Example: a check that cannot be asked

| Check | `onError` of the step | Runs | Error |
| ----- | --------------------- | ---- | ----- |
| `before` with `title === 'Form $n'` | `continue` | nothing | `checkFailed` |
| `before` with `equals: "$gone"`, which has no value | `continue` | nothing | `checkFailed` |
| `after` with `equals: "$gone"` | `continue` | the step, and nothing after it | `readBackFailed` |

##### Example: what is compared

- **GIVEN** `equals` is `café` with one character for `é`
- **WHEN** the page gives `café` with an `e` and a combining accent, or with the same character
- **THEN** the first ends the run with `checkFailed`, and the second lets the step run

---
### Requirement: A dialog of a step

A step SHALL accept `dialog`, an object with `from`, `message` and `button`, all text, and `within`, a whole number of milliseconds from 1 to 600000, 10000 if it is left out: a dialog is in time when a look sees it that began by then, and the look for the press as well; the time starts when the command is started, and what it needs to come up counts (#493). A `message` or a `button` without a character that can be seen SHALL be refused, because Accessibility does not tell an empty text from a missing one. It is for the commands `click`, `fill`, `js`, `press` and `type`, and SHALL be refused for every other one. `from` is the address in the heading of the dialog: scheme, host and, if it has one, port, with nothing behind it. `message` is the whole text that the page gives the dialog. `button` is the title of a button.

The program SHALL look for the dialog while the command of the step runs, because a page stands still until its dialog is answered, and only in the window of the step. The tab is looked up once, before the step, with the target of the step or, where it names none, that of the run, and the command gets this very tab, by its window id and its position, so that both are about the same one. The command goes to Safari itself and not through the daemon, which runs one script after the other and would stand still until the dialog is answered. When the run ends before its command does, the program SHALL end the process of the command, so that it does not go on with the page, and an error that no dialog came says so: what the command did by then is not known. A target that is an address stays an address, because another page can stand at that position by then; the command looks for it again and fails when it is gone. A target of the step stays among its words, where a secret in it is treated as in any other word. It SHALL press the button when all of these hold, and only then:

1. the dialog has two texts, the heading that Safari writes and what the page says;
2. the heading has one address, and it is `from`. The address is taken out of the heading without a look at `from`. Behind a quotation mark or an opening bracket it goes to the mark that closes it, which there has to be once. Else it stands behind nothing, white space, a colon, also a full-width one, or a letter that is not ASCII, and goes to the next white space or full-width colon, without a colon at its end. Behind it, up to the next white space, where a space without a width is none, nothing in ASCII may follow but a colon, a quotation mark, `)` or `>`: else it is not known where it ends, and the heading does not count;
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

##### Example: a command that has not ended

- **GIVEN** `"within": 300`, and a command that has neither ended nor opened a dialog after 300 ms
- **THEN** the error is `dialogNotPressed`, it says that the command was stopped, and the process of the command is ended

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

---
### Requirement: Reuse validated exec steps

Routing and marker diagnostics SHALL use the already validated steps from the same exec invocation.

#### Scenario: Reuse validated exec steps

- **WHEN** a valid script is considered for daemon dispatch and falls back to local execution
- **THEN** the same parsed steps drive both decisions and no second parse of the source is needed.

<!-- @trace
source: idd-653-reuse-parsed-steps
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/ExecPathParityTests.swift
  - Sources/SafariBrowser/Commands/ExecCommand.swift
-->
