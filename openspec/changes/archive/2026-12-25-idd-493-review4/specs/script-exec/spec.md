## MODIFIED Requirements

### Requirement: Shared target resolution

The `exec` command SHALL accept the standard TargetOptions flags. Ten of them are *target flags*, a closed list: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window`, `--window-id`, `--tab-in-window`, `--document`, `--tab` and `--profile`. `--first-match` and `--mark-tab` are not target flags and do not replace the exec-level target. When a step includes any target flag in front of the first `--` it may have, in `args` or in `cmd`, written as `--window 2` or as `--window=2` (`--profile` included), that step SHALL resolve using only its own target flags, which replace the exec-level ones for that step on both paths, and that resolution SHALL NOT replace the exec-level one. The replacement is whole: an exec-level `--profile` does not restrict a step that names a target flag of its own. A step that carries `--first-match` and no target flag keeps the exec-level target and is not run in-process (see Requirement: Daemon-routed execution when available), so its own `--first-match` is honoured. A multi-match `--url` at `exec` level SHALL fail closed on an ambiguous match unless `--first-match` is supplied, as the ambiguous-window-match rules say for other commands (the warning those rules write to stderr is not written on the daemon path, #220); ambiguity and `--first-match` SHALL be decided at each resolution of the exec-level target.

On the daemon path, the exec-level target SHALL be resolved when the first dispatched step needs it, not before the run (the tab-ownership marker, `--mark-tab`, is the one exception: it reads and rewrites the target's title before the first step and, in ephemeral mode, again when the run ends, and it resolves the target within `--profile` like everything else): a step skipped by `if:`, a `documents` step, and a step whose command cannot run in-process SHALL NOT trigger a resolution, and a step whose command cannot run in-process SHALL fail before any resolution. A successful resolution SHALL be reused by a later step only if the exec-level target is a URL pattern (`--url`, `--url-exact`, `--url-endswith`, or `--url-regex`, with or without `--profile`), and a check made immediately before that step, in one AppleScript, confirms that the resolved window and tab position still shows the address, whole and character for character, that the tab showed when it was resolved; that condition does not oblige reuse: a resolution that carries no window identity (an enumeration without window ids) is never reused and every step resolves afresh. This is a closed list; no other target form SHALL be reused on the grounds that it resembles one. Any other address SHALL make the check fail, also one the pattern accepts, and also when a step of the script itself opened it; the target is then resolved afresh, which reports an ambiguous match when more than one tab matches. With `--first-match` it takes the first match instead, which can be another tab. When the tab it takes shows another address than the tab found before it in the run, one note on stderr SHALL say that it can be another tab and name both by window id and tab, without an address, also when the position is the same. A tab that only moved SHALL NOT be reported, and nothing SHALL be reported without `--first-match`. The check compares the address, not the tab: a tab with the same address in that position is not told from the resolved one (#188). Every other exec-level target form — `--document N`, `--tab N`, `--window N`, `--window N --tab-in-window M`, `--window-id W`, `--window-id W --tab-in-window M`, `--profile` alone, and no target flag — SHALL be resolved afresh for every step. An exec-level `--window N` (with or without `--tab-in-window M`, with or without `--profile`) SHALL first be resolved to its window id once, after the script has been parsed and its step limit checked and before it is routed to either path (see document-targeting, "Window number resolved to its id at command start"), when some step names no target flag of its own and is not a `documents` step without a check, or the tab-ownership marker is requested; every step on both paths SHALL then receive it as `--window-id W` (with the same `--tab-in-window M` and `--profile`), and resolving it afresh SHALL NOT count windows again. When the id cannot be read at that point (the cases document-targeting lists as keeping the position), the steps SHALL receive `--window N` unchanged. Under `--profile`, an enumeration that times out or fails at that point is not one of those cases: it SHALL be `exec`'s own error, no step SHALL run and no per-step result SHALL be printed; a cancellation SHALL stop the command the same way. On the daemon path, one more attempt SHALL be made for a `--window N` that arrived unchanged, and every later step of that request SHALL use what that attempt returned: when the request wraps the run in the tab-ownership marker, the attempt SHALL be made before the title is read, the wrap, every step and the unwrap SHALL address what it returned (the window id, or the position when the id could not be read again), and an attempt that raises an error SHALL fail the request as a whole, before any title is read; otherwise the first step that needs the exec-level target SHALL make it, and an attempt that raises an error (under `--profile`, an enumeration that times out or fails) SHALL be that step's error and SHALL NOT be recorded as the request's answer, so the next step that needs the exec-level target makes the attempt again. On the step-by-step path, each step is a command of its own that reads `--window N` again at its own start, pins for itself and writes its own note if it cannot; so after a failed read, two steps can pin to different windows if a window is raised between them (the between-two-commands limit, not fixed here). An exec-level `--window-id W` that arrives with the record of the `--window N` it was read from, under `--profile`, SHALL be checked against the profile by the daemon itself, once per request, at the same two points (before the marker reads the title, or at the first step that needs the target): the record is text from the client and SHALL NOT stand for that check (see document-targeting). Only a check that passes is recorded: one that fails or raises an error at a step is made again by the next step that needs the target. A request whose id belongs to another profile SHALL read nothing from that window. A step whose own target flags include `--window N` SHALL resolve it to its window id at the start of that step, on both paths, except a `documents` step, which reads no single target. If the check fails or raises any error while the request is not cancelled, the system SHALL discard the resolution and resolve afresh; when the request is cancelled, whatever error the check raised, the system SHALL propagate the cancellation without resolving. A failed resolution SHALL leave nothing to reuse.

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

---
### Requirement: Checks of a step

A step SHALL accept `before` and `after`, each an object with `js` and `equals`, both text, and `after` also with `within`, a whole number of milliseconds from 0 to 600000, 5000 if it is left out (#493). The code SHALL run as a `js` step with the target of the step: with the target flags of the step and its `--first-match`, in whichever way they are written, and with the target of the run where the step names none. The target is looked up at each question, as each step looks it up: when the step itself makes another tab or window the one that these flags name, `after` asks there. Flags that name one tab whatever happens are `--window-id` with `--tab-in-window`, or a `--url` that only one tab matches. So does a check of a `documents` step, which has no tab itself. What the code gives SHALL be `equals`, byte for byte, apart from line breaks at the ends of both, which the value of a step does not have either; two spellings of an accented letter are two texts. `js` prints nothing also when another page came while the code ran, so when `equals` is empty, nothing SHALL be the answer twice in a row before it counts. References are values in both, as in the arguments of a step. A `before` that does not hold SHALL end the run before the step runs, with the error `checkFailed`. An `after` SHALL be asked again by the CLI, about four times a second, until it holds or its time is over, because a timer inside of the page runs slowly in a tab that nobody sees; then the run SHALL end with the error `readBackFailed`, whose message says that the step did run. A check that cannot be asked, because a name in it has no value or stands where no value can stand, holds no more than one that fails: it SHALL end the run at once, with the same two errors. All of them SHALL end the run whatever `onError` says. `onError: continue` is about the error of the step, and not about what the next step needs: when a step with `after` fails, also before its command ran, `after` SHALL be asked, and when it does not hold, the run SHALL end with `readBackFailed`, whose message has the error of the step as well; when it holds, the error of the step is recorded and the run goes on. With `abort` a step that fails ends the run, and nothing is asked. With command pacing each question waits as any `js` command does. Without a check a step runs as before. A script with a check SHALL NOT be sent to the daemon as a whole, because an older one does not know it.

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
