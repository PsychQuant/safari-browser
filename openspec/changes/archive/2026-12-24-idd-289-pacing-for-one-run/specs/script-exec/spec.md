## MODIFIED Requirements

### Requirement: Step object schema

Each step object SHALL support the following keys, all optional except `cmd`:

| Key | Type | Required | Meaning |
|---|---|---|---|
| `cmd` | string | yes | Subcommand name, e.g., `"click"`, `"get url"`, `"storage local get"` |
| `args` | array of strings | no (default `[]`) | Positional arguments to the subcommand |
| `var` | string | no | Name under which to bind this step's result for later reference |
| `if` | string | no | Expression evaluated against captured variables; step skipped when false |
| `onError` | string | no (default `"abort"`) | `"abort"` or `"continue"` |
| `pacing` | string | no | `"cauchy"` or `"off"`: the pacing of this step (see `command-pacing`); any other value is `invalidStepSchema` |

Unknown keys SHALL be rejected with error code `invalidStepSchema`. This is strict by design — typos like `"command"` for `"cmd"` fail loudly rather than being silently ignored.

#### Scenario: minimal step object

- **WHEN** a step is `{"cmd": "get url"}`
- **THEN** the command SHALL execute `get url` with no args and no variable binding

#### Scenario: unknown key is rejected

- **WHEN** a step contains `{"cmd": "click", "command": "button"}`
- **THEN** parsing SHALL fail with `{"error":{"code":"invalidStepSchema","message":"unknown key 'command' in step 0"}}`
- **AND** no steps SHALL execute
