## ADDED Requirements

### Requirement: Reuse validated exec steps

Routing and marker diagnostics SHALL use the already validated steps from the same exec invocation.

#### Scenario: Reuse validated exec steps

- **WHEN** a valid script is considered for daemon dispatch and falls back to local execution
- **THEN** the same parsed steps drive both decisions and no second parse of the source is needed.
