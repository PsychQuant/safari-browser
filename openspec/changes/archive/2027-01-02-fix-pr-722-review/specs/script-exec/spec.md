## MODIFIED Requirements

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
