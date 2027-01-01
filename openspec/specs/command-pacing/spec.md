# command-pacing Specification

## Purpose

Provide opt-in, bounded randomized spacing after CLI operations without requiring callers to insert explicit waits. Keep command results, cancellation boundaries, and execution modes consistent while preserving default speed.

## Requirements

### Requirement: Explicit environment policy

The CLI SHALL treat an absent, empty, or `off` value of `SAFARI_BROWSER_PACING` as disabled and `cauchy` as enabled. Other values SHALL fail before an eligible operation executes. Enabled policy SHALL accept optional numeric `SAFARI_BROWSER_PACING_MIN_MS`, `SAFARI_BROWSER_PACING_MAX_MS`, `SAFARI_BROWSER_PACING_MEDIAN_MS`, and `SAFARI_BROWSER_PACING_SCALE_MS`, using the existing truncated Cauchy defaults and adaptive scale. It SHALL reject nonfinite, invalid-distribution, nonrepresentable-nanosecond and max-above-3600000ms configurations before effects. Disabled policy SHALL ignore ancillary pacing parameters and perform no extra sleep. Global pacing SHALL NOT expose a seed.

The CLI SHALL also take the policy from flags in front of the command (#289): `--pacing cauchy|off`, `--pacing-min-ms`, `--pacing-max-ms`, `--pacing-median-ms` and `--pacing-scale-ms`, each as `--flag value` or `--flag=value`. Each SHALL stand for its variable, for that one run only and for the processes of the steps that the run starts, and SHALL win over it; a number that no flag gives SHALL come from its variable. Only flags in front of the command are read: behind it the text can be something that the command was given, and an unknown option there that begins with `--pacing` SHALL be answered with where it goes. In front of the command, another argument that begins with `--pacing` (a mistyped name, or a flag and its value in one argument) SHALL be answered with the flags that there are, and not with where they go. A flag without a value, another mode, a number that is not finite, and a number flag while pacing is not `cauchy`, SHALL each fail before the command, also when the command asks for help. A pacing flag for `mcp`, which starts its commands later, SHALL fail before the server starts, with a command that starts it with the variables of the flags and the other arguments that were given; the help of `mcp` starts no server and SHALL be shown. The error about a value that is not a finite number SHALL name the flag or the variable that gave it; the error about numbers that do not fit together, or a maximum that is too large, SHALL name the variables and the flags, and that the flags need `--pacing cauchy`, because the numbers of a paced step can be wrong in a run that is not paced. The help of the program SHALL name the flags, and say that `exec` waits after each step and which commands get no wait.

A step of an `exec` script SHALL be able to have `pacing`, `"cauchy"` or `"off"`, which wins over the policy of the run for that step. The daemon does not wait between the steps that it runs, so a script with a `"cauchy"` step SHALL run each step as its own command, but for a plain delay (requirement "Local fixed-duration waits" of `wait`), and the daemon SHALL refuse one that is sent to it, before its first step. A script with a `"cauchy"` step whose numbers are not valid SHALL fail before its first step, also when the run is not paced or has `off`. A step with `"off"` SHALL NOT change where a script runs.

#### Scenario: Explicit off overrides inherited parameters
- **WHEN** pacing is `off` and inherited pacing numeric parameters are invalid
- **THEN** the command SHALL retain its original execution behavior without pacing validation failure or additional sleep

#### Scenario: A flag for one run
- **WHEN** the user gives a pacing flag in front of a command, or a pacing to a step
- **THEN** it is the policy of that run or step, whatever the variable says, and of nothing that comes later

##### Example: the flag before the variable

| Variables | Flags | Wait |
| --------- | ----- | ---- |
| none | `--pacing cauchy --pacing-min-ms 150 --pacing-median-ms=160 --pacing-max-ms 170` | 150 to 170 ms |
| `cauchy`, an invalid minimum | `--pacing off` | none, and no error |
| `off`, an invalid minimum | `--pacing cauchy` | an error that names the variable of the minimum |
| `cauchy` | `--pacing-min-ms 150 --pacing-median-ms 160 --pacing-max-ms 170` | 150 to 170 ms |

##### Example: the variable of each flag

- **GIVEN** `--pacing cauchy`, `--pacing-min-ms 150`, `--pacing-max-ms 170`, `--pacing-median-ms 160` and `--pacing-scale-ms 3`, each as two arguments, and again each as one with `=`
- **WHEN** they stand in front of a command
- **THEN** they are `SAFARI_BROWSER_PACING` and its `_MIN_MS`, `_MAX_MS`, `_MEDIAN_MS` and `_SCALE_MS`, and every wait that is drawn is 150 to 170 ms

##### Example: flags that cannot be used

| Command line | Error |
| ------------ | ----- |
| `--pacing fast history` | `--pacing must be cauchy or off` |
| `--pacing cauchy --pacing-min-ms soon history` | `--pacing-min-ms must be a finite number of milliseconds` |
| `--pacing-min-ms 5 history` | `--pacing-min-ms needs --pacing cauchy` |
| `--pacing off mcp` | `SAFARI_BROWSER_PACING=off safari-browser mcp` |
| `--pacing cauchy`, a minimum of 500, a median of 800 and a maximum of 1000, `mcp` | `SAFARI_BROWSER_PACING=cauchy SAFARI_BROWSER_PACING_MAX_MS=1000 SAFARI_BROWSER_PACING_MEDIAN_MS=800 SAFARI_BROWSER_PACING_MIN_MS=500 safari-browser mcp` |
| `--pacing cauchy mcp --timeout=600` | `SAFARI_BROWSER_PACING=cauchy safari-browser mcp '--timeout=600'` |
| `--pacing cauchy mcp --help` | none: the help of `mcp` |
| `--pacing-mn-ms 5 history` | `'--pacing-mn-ms' is not a pacing flag`, and the names of the flags |
| `"--pacing cauchy" history` | `'--pacing cauchy' is not a pacing flag`, and the names of the flags |
| `--pacing fast --help` | `--pacing must be cauchy or off` |
| `history --pacing cauchy` | `--pacing goes before the command` |

##### Example: a step with its own pacing

- **GIVEN** a script of three steps: no `pacing`, `"cauchy"`, `"off"`
- **WHEN** it runs without a pacing flag, and again with `--pacing cauchy`
- **THEN** first only the second step waits, then the first two
- **AND** with `--pacing cauchy --pacing-min-ms 7`, all three steps get that number

##### Example: a number that a paced step cannot use

- **GIVEN** `SAFARI_BROWSER_PACING_MIN_MS=x`, no pacing or `off` for the run, and a script of two steps
- **WHEN** the second step has `"cauchy"`
- **THEN** the script fails with an error that names the variable, and no step runs
- **AND** when it has `"off"`, both steps run

##### Example: a number that a paced step of a script cannot use

- **GIVEN** the same variable, and a script from the library whose second step has `"cauchy"`
- **WHEN** `script run` runs it
- **THEN** it fails with an error that names the variable, and no step runs; with `"off"` both run

##### Example: a check of a step

- **GIVEN** a script of three steps: no `pacing`, `"cauchy"` with an `after`, `"off"`
- **WHEN** `script run` runs it without a pacing flag
- **THEN** the second step and its check have the pacing `cauchy`, the first step has none, and the third has `off`

##### Example: a step of a run with a secret

- **GIVEN** a run that keeps away from the daemon because it has a secret, and a step with `"cauchy"` that has none itself
- **WHEN** the process of the step is started
- **THEN** its environment says both, each once

##### Example: where a script with a paced step runs

- **GIVEN** a live daemon and a script of two `get url` steps
- **WHEN** the second has no `pacing`, or `"off"`
- **THEN** the script goes to the daemon
- **AND** when it has `"cauchy"`, each step runs as its own command, and a daemon that gets the script refuses it

#### Scenario: Invalid enabled settings do not execute
- **WHEN** pacing is enabled with min greater than median or max above 3600000ms
- **THEN** the CLI SHALL report a configuration error on stderr before invoking the operation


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
### Requirement: One bounded delay at the command boundary

For an eligible public command, the CLI SHALL validate and draw one duration before invoking the operation, then await that duration once after operation success or runtime error. It SHALL reuse the existing truncated Cauchy sampler and checked nanosecond conversion, draw anew per operation, and preserve the operation's output and error after a completed wait. Nearly fixed distributions SHALL retain the existing warning. It SHALL NOT clamp invalid draws or substitute an unbounded sleep.

#### Scenario: Ordering and runtime failure
- **WHEN** an eligible command throws a runtime error under enabled pacing
- **THEN** events SHALL occur in the order prepare, operation, sleep, original error propagation
- **AND** the operation SHALL execute exactly once

#### Scenario: Preparation failure
- **WHEN** configuration or sampling fails
- **THEN** neither the operation nor its post-operation sleep SHALL execute

---
### Requirement: Explicit exemptions and wrapper ownership

Help, root and command-group usage, parse or parser-validation errors, explicit `wait`, all daemon management commands, long-lived MCP or daemon hosts, and hidden wrappers SHALL NOT receive an additional pacing wait. Hidden one-shot wrappers SHALL apply the policy to their eligible inner command exactly once. The containers `exec` and `script run` SHALL NOT wait after the entire batch; each actually dispatched eligible step SHALL own its wait. A question of a `before` or an `after` is a `js` command and owns its wait too. Skipped steps SHALL NOT wait. Explicit wait steps SHALL retain their own semantics without extra pacing.

#### Scenario: Help remains available
- **WHEN** help is requested while the pacing variables are invalid (an invalid flag is an error, see the requirement about the policy)
- **THEN** the CLI SHALL produce its normal help response without pacing validation or sleep

#### Scenario: Two steps and one skipped step
- **WHEN** a batch dispatches two eligible steps and skips a third by its condition
- **THEN** there SHALL be two additional waits, one after each dispatched operation, and no container or skipped-step wait

#### Scenario: A container adds no wait
- **WHEN** `exec` or `script run` ends
- **THEN** it SHALL add no wait to those of the steps that it dispatched

##### Example: containers without steps

- **GIVEN** pacing that is on, and a script file with `[]`
- **WHEN** `exec --script` runs it, and again `script run` by its name
- **THEN** neither waits

#### Scenario: One-shot wrapper does not double wait
- **WHEN** isolated MCP invokes an eligible inner command through its hidden wrapper
- **THEN** the inner command SHALL receive one wait and the wrapper SHALL receive none

---
### Requirement: Cancellation never replays an operation

Enabled pacing SHALL check cancellation before invoking an operation. Operation cancellation or an already cancelled task SHALL stop additional waiting. Cancellation during a post-operation wait SHALL NOT rerun the operation. If the operation succeeded, pacing interruption SHALL produce a nonzero result with a fixed diagnostic stating that the operation already executed and effects are not undone. If the operation already failed, that original error SHALL remain authoritative. Existing OS signal handling and MCP deadlines SHALL remain unchanged, with pacing time included in the invocation budget and unknown-outcome semantics retained after effects.

#### Scenario: Cancel after a side effect
- **WHEN** a fixture records its operation effect and cancellation interrupts the following sleep
- **THEN** the effect count SHALL remain one
- **AND** the result SHALL NOT claim that the operation was never executed

#### Scenario: Preserve an earlier operation error
- **WHEN** an operation fails and its pacing wait is interrupted
- **THEN** the original operation error SHALL be propagated without a retry

---
### Requirement: Consistent callers and documented scope

Standalone CLI, isolated MCP and persistent MCP SHALL use the same parsed-command pacing boundary. Policy scope SHALL be one invocation and SHALL NOT leak between persistent calls. Documentation SHALL specify enable/disable examples, parameter units/defaults, exemptions, exec routing cost, and that MCP timeout includes the added waits. It SHALL distinguish per-caller pacing from cross-process rate limiting and SHALL NOT promise avoidance of remote anti-bot measures. Defaults SHALL remain disabled.

#### Scenario: Persistent policy isolation
- **WHEN** an enabled invocation is followed by a disabled invocation in the same process
- **THEN** only the enabled invocation SHALL add a wait
- **AND** the previous invocation's policy SHALL NOT remain active

#### Scenario: Caller parity
- **WHEN** the same eligible non-GUI runtime-failure fixture runs through standalone, isolated and persistent modes with the same policy
- **THEN** all modes SHALL preserve the original error result and apply one bounded wait
