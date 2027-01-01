## MODIFIED Requirements

### Requirement: Local fixed-duration waits

When a script runs step by step, `exec` MAY perform a plain delay itself, without a child process. A plain delay is a step whose `cmd` is `wait` and whose `args` have exactly one argument which, once its variables have their values, is made of the digits 0 to 9 only and is a duration that `wait` accepts, in a run without an exec-level target and without a timing trace. Every other `wait` step SHALL run as its own command.

#### Scenario: Local fixed-duration waits

- **WHEN** an untraced script waits a fixed number of milliseconds without a target
- **THEN** its output stays empty, and the checks around the step and its cancellation stay as they are

##### Example: what is a plain delay

| Arguments | Run | A plain delay |
| --------- | --- | ------------- |
| `250` | no target, no trace | yes |
| `0012` | no target, no trace | yes, 12 ms |
| `$ms`, which is `250` | no target, no trace | yes |
| `250` | with `--profile Work` | no |
| `250` | with a timing trace | no |
| `--`, `0` | no target, no trace | no |
| `12.5` | no target, no trace | no |
| `--for-url`, `x` | no target, no trace | no |
