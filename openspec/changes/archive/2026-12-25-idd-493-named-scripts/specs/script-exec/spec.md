## ADDED Requirements

### Requirement: Checks of a step

A step SHALL accept `before` and `after`, each an object with `js` and `equals`, both text, and `after` also with `within`, a whole number of milliseconds from 0 to 600000, 5000 if it is left out (#493). The code SHALL run as a `js` step in the tab of the step, with the target of the step if it names one, and what it gives SHALL be exactly `equals`. References are values in both, as in the arguments of a step. A `before` that does not hold SHALL end the run before the step runs, with the error `checkFailed`. An `after` SHALL be asked again by the CLI, about four times a second, until it holds or its time is over, because a timer inside of the page runs slowly in a tab that nobody sees; then the run SHALL end with the error `readBackFailed`, whose message says that the step did run. Both SHALL end the run whatever `onError` says. Without a check a step runs as before. A script with a check SHALL NOT be sent to the daemon as a whole, because an older one does not know it.

#### Scenario: A step with a check

- **WHEN** a step that changes something has `before` and `after`
- **THEN** it runs only on the page it was written for, and the next step only after the change is there

##### Example: what runs

| `before` gives | `after` gives | Runs | Error |
| -------------- | ------------- | ---- | ----- |
| what it should | first something else, then what it should | the step and the next one | none |
| something else | not asked | nothing more | `checkFailed`, also with `onError: "continue"` |
| what it should | something else until the time is over | the step, and nothing after it | `readBackFailed` |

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
| `onError` | string | no (default `"abort"`) | `"abort"` or `"continue"` |

Unknown keys SHALL be rejected with error code `invalidStepSchema`. This is strict by design — typos like `"command"` for `"cmd"` fail loudly rather than being silently ignored.

#### Scenario: minimal step object

- **WHEN** a step is `{"cmd": "get url"}`
- **THEN** the command SHALL execute `get url` with no args and no variable binding

#### Scenario: unknown key is rejected

- **WHEN** a step contains `{"cmd": "click", "command": "button"}`
- **THEN** parsing SHALL fail with `{"error":{"code":"invalidStepSchema","message":"unknown key 'command' in step 0"}}`
- **AND** no steps SHALL execute

##### Example: a check with a key that it does not have

- **GIVEN** a step whose `after` has `js`, `equals` and `x`, one whose `before` has `within`, and one whose `before` has no `equals`
- **WHEN** the script is read
- **THEN** each is refused with a message that names the key, and nothing runs
