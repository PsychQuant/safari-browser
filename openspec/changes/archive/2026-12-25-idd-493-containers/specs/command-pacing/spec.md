## MODIFIED Requirements

### Requirement: Explicit exemptions and wrapper ownership

Help, root and command-group usage, parse or parser-validation errors, explicit `wait`, all daemon management commands, long-lived MCP or daemon hosts, and hidden wrappers SHALL NOT receive an additional pacing wait. Hidden one-shot wrappers SHALL apply the policy to their eligible inner command exactly once. The containers `exec` and `script run` SHALL NOT wait after the entire batch; each actually dispatched eligible step SHALL own its wait. A question of a `before` or an `after` is a `js` command and owns its wait too. Skipped steps SHALL NOT wait. Explicit wait steps SHALL retain their own semantics without extra pacing.

#### Scenario: Help remains available
- **WHEN** help is requested with invalid pacing settings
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
