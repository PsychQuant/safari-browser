## MODIFIED Requirements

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
