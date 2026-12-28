## MODIFIED Requirements

### Requirement: Shared target resolution

The `exec` command SHALL accept the standard TargetOptions flags. Ten of them are *target flags*, a closed list: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window`, `--window-id`, `--tab-in-window`, `--document`, `--tab` and `--profile`. `--first-match` and `--mark-tab` are not target flags and do not replace the exec-level target. When a step includes any target flag in front of the first `--` it may have, in `args` or in `cmd`, written as `--window 2` or as `--window=2` (`--profile` included), that step SHALL resolve using only its own target flags, which replace the exec-level ones for that step on both paths, and that resolution SHALL NOT replace the exec-level one. The replacement is whole: an exec-level `--profile` does not restrict a step that names a target flag of its own. A step that carries `--first-match` and no target flag keeps the exec-level target and is not run in-process (see Requirement: Daemon-routed execution when available), so its own `--first-match` is honoured. A multi-match `--url` at `exec` level SHALL fail closed on an ambiguous match unless `--first-match` is supplied, as the ambiguous-window-match rules say for other commands (the warning those rules write to stderr is not written on the daemon path, #220); ambiguity and `--first-match` SHALL be decided at each resolution of the exec-level target.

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
