## MODIFIED Requirements

### Requirement: Variable capture and substitution

When a step declares `"var": "<name>"`, the command SHALL store the step's result string under that name in a per-invocation variable store. In subsequent steps, a reference `$name` inside any string element of `args` — a `$` followed by a letter or `_` and then letters, digits or `_` — SHALL be looked up in the store and substituted before dispatch. In the code of a step the value is inserted as a string of JavaScript, as the next paragraphs say; in every other argument the text itself is inserted. A `$` followed by anything else (`$1`, `$%`) is not a reference and passes through unchanged. Unresolved references SHALL produce error code `undefinedVariable`. The literal string `\$` SHALL pass through as `$` without lookup. Variable scope SHALL be limited to one `exec` invocation.

Two things are code, a closed list: each argument of a `js` step that is neither an option nor the value of an option (the value of `--url`, `--file` or `--output`, for example, is not code), and the value of `--js` of a `wait` step, also written `--js=…`. The command is read as it is dispatched, by the words of `cmd`: `js --large` and `js` with a space after it are `js`. A page decides what its title and its address say, so in code a captured value SHALL never become code by itself: `$name` SHALL be replaced by the value as a JSON string literal, quotes included. A captured number is a string there as well (`Number($n) + 1`).

A `$name` in code SHALL stand where a value can stand, and a condition of `wait --js` that has a `$name` SHALL be an expression, because `wait` asks whether its value is true: one that is a statement, such as `return document.title !== $t`, one with a `;` behind it, two lines that are not one expression, or one whose parentheses are not in pairs, such as `$t); (1`, which closes the ones that `wait` puts around it (#514), SHALL fail in the same way (#500). A condition without a `$name` is not checked for that, one that has only `${raw:name}` neither: the captured text is put in, and the condition is sent unless that text makes it begin with `-`, which stops the step with `valueReadAsOption` as in any other argument. When it is inside a string, a template, a regular expression or a comment, or when the code does not parse with the value in its place (a missing `+`, as in `'a' $x`), the step SHALL fail with error code `referenceIsNotAValue` and SHALL NOT be dispatched, on both paths; the message SHALL say how to write it, that a condition is an expression whose parentheses are in pairs, and SHALL NOT contain the captured text. In a template, `${$name}` is a place for a value.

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
### Requirement: Shared target resolution

The `exec` command SHALL accept the standard TargetOptions flags. Ten of them are *target flags*, a closed list: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window`, `--window-id`, `--tab-in-window`, `--document`, `--tab` and `--profile`. `--first-match` and `--mark-tab` are not target flags and do not replace the exec-level target. When a step includes any target flag in front of the first `--` it may have, in `args` or in `cmd`, written as `--window 2` or as `--window=2` (`--profile` included), that step SHALL resolve using only its own target flags, which replace the exec-level ones for that step on both paths, and that resolution SHALL NOT replace the exec-level one. The replacement is whole: an exec-level `--profile` does not restrict a step that names a target flag of its own. A step that carries `--first-match` and no target flag keeps the exec-level target and is not run in-process (see Requirement: Daemon-routed execution when available), so its own `--first-match` is honoured. A multi-match `--url` at `exec` level SHALL fail closed on an ambiguous match unless `--first-match` is supplied, as the ambiguous-window-match rules say for other commands (the warning those rules write to stderr is not written on the daemon path, #220); ambiguity and `--first-match` SHALL be decided at each resolution of the exec-level target.

On the daemon path, the exec-level target SHALL be resolved when the first dispatched step needs it, not before the run (the tab-ownership marker, `--mark-tab`, is the one exception: it reads and rewrites the target's title before the first step and, in ephemeral mode, again when the run ends, and it resolves the target within `--profile` like everything else): a step skipped by `if:`, a `documents` step, and a step whose command cannot run in-process SHALL NOT trigger a resolution, and a step whose command cannot run in-process SHALL fail before any resolution. A successful resolution SHALL be reused by a later step only if the exec-level target is a URL pattern (`--url`, `--url-exact`, `--url-endswith`, or `--url-regex`, with or without `--profile`), and a check made immediately before that step, in one AppleScript, confirms that the resolved window and tab position still shows the address, whole and character for character, that the tab showed when it was resolved; that condition does not oblige reuse: a resolution that carries no window identity (an enumeration without window ids) is never reused and every step resolves afresh. This is a closed list; no other target form SHALL be reused on the grounds that it resembles one. Any other address SHALL make the check fail, also one the pattern accepts, and also when a step of the script itself opened it; the target is then resolved afresh, which reports an ambiguous match when more than one tab matches. With `--first-match` it takes the first match instead, which can be another tab. When the tab it takes shows another address than the tab found before it in the run, one note on stderr SHALL say that it can be another tab and name both by window id and tab, without an address, also when the position is the same. A tab that only moved SHALL NOT be reported, and nothing SHALL be reported without `--first-match`. The check compares the address, not the tab: a tab with the same address in that position is not told from the resolved one (#188). Every other exec-level target form — `--document N`, `--tab N`, `--window N`, `--window N --tab-in-window M`, `--window-id W`, `--window-id W --tab-in-window M`, `--profile` alone, and no target flag — SHALL be resolved afresh for every step. An exec-level `--window N` (with or without `--tab-in-window M`, with or without `--profile`) SHALL first be resolved to its window id once, after the script has been parsed and its step limit checked and before it is routed to either path (see document-targeting, "Window number resolved to its id at command start"), when some step names no target flag of its own and is not a `documents` step, or the tab-ownership marker is requested; every step on both paths SHALL then receive it as `--window-id W` (with the same `--tab-in-window M` and `--profile`), and resolving it afresh SHALL NOT count windows again. When the id cannot be read at that point (the cases document-targeting lists as keeping the position), the steps SHALL receive `--window N` unchanged. Under `--profile`, an enumeration that times out or fails at that point is not one of those cases: it SHALL be `exec`'s own error, no step SHALL run and no per-step result SHALL be printed; a cancellation SHALL stop the command the same way. On the daemon path, one more attempt SHALL be made for a `--window N` that arrived unchanged, and every later step of that request SHALL use what that attempt returned: when the request wraps the run in the tab-ownership marker, the attempt SHALL be made before the title is read, the wrap, every step and the unwrap SHALL address what it returned (the window id, or the position when the id could not be read again), and an attempt that raises an error SHALL fail the request as a whole, before any title is read; otherwise the first step that needs the exec-level target SHALL make it, and an attempt that raises an error (under `--profile`, an enumeration that times out or fails) SHALL be that step's error and SHALL NOT be recorded as the request's answer, so the next step that needs the exec-level target makes the attempt again. On the step-by-step path, each step is a command of its own that reads `--window N` again at its own start, pins for itself and writes its own note if it cannot; so after a failed read, two steps can pin to different windows if a window is raised between them (the between-two-commands limit, not fixed here). When `exec` could not read the id, runs the script step by step, and more than one step uses the exec-level target, it SHALL write one line before the first step that says so, and that `--window-id` names one window for all steps (#563). That line SHALL NOT say that the steps cannot read the id, because they may. An exec-level `--window-id W` that arrives with the record of the `--window N` it was read from, under `--profile`, SHALL be checked against the profile by the daemon itself, once per request, at the same two points (before the marker reads the title, or at the first step that needs the target): the record is text from the client and SHALL NOT stand for that check (see document-targeting). Only a check that passes is recorded: one that fails or raises an error at a step is made again by the next step that needs the target. A request whose id belongs to another profile SHALL read nothing from that window. A step whose own target flags include `--window N` SHALL resolve it to its window id at the start of that step, on both paths, except a `documents` step, which reads no single target. If the check fails or raises any error while the request is not cancelled, the system SHALL discard the resolution and resolve afresh; when the request is cancelled, whatever error the check raised, the system SHALL propagate the cancellation without resolving. A failed resolution SHALL leave nothing to reuse.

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
- **THEN** `exec` writes one line that each step looks up which window is number 2
- **AND** it writes nothing when one step uses that target, when the other step names a window of its own, or when the daemon ran the script

---
### Requirement: Exec subprocess stderr delivery
The subprocess dispatcher SHALL drain stdout and stderr concurrently. It SHALL forward stderr for successful and failed steps without inserting diagnostics into stdout JSON values. The `message` of a failed step SHALL be `AppleScript error: ` and then the stderr of its command without the lines at its front that begin with `note: ` or `[daemon fallback: `, which say what happened on the way and not what failed (#377, #379); those lines SHALL still go to stderr. Nothing behind the first other line SHALL be left out, and a stderr of nothing but such lines SHALL be in the message as it is. When the command wrote nothing to stderr, the message SHALL have what it wrote to stdout in that place. Any other line in front of the error, such as a `warning: `, stays in the message.

#### Scenario: The message of a failed step
- **WHEN** the command of a step writes a note and then fails
- **THEN** the message of the step does not have the note.

##### Example: what the message is

| stderr of the command | Message, behind `AppleScript error: ` |
| --------------------- | ------- |
| the note about `--window 2`, then `Error: no window` | `Error: no window` |
| `[daemon fallback: …]`, the note, `[daemon fallback: …]`, `Error: no window`, `note: of the page` | `Error: no window` and `note: of the page` |
| `Error: no window`, then the note | both lines |
| the note alone | the note |
| `warning: --first-match resolved`, then the note, then `Error: no window` | all three lines |
| nothing, and `not marked` on stdout | `not marked` |

#### Scenario: Both pipes exceed capacity
- **WHEN** a subprocess writes more than 128 KiB to both stdout and stderr before exiting
- **THEN** dispatch completes and preserves all output without waiting for an undrained pipe.
