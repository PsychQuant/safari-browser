## ADDED Requirements

### Requirement: Permission-free fixed delay

A standalone wait with exactly one valid decimal millisecond value SHALL perform no permission attribution probe. All page and target operations SHALL retain their existing decisions.

#### Scenario: Permission-free fixed delay

- **WHEN** the invocation is a fixed local timer or a page-related wait
- **THEN** the local timer needs no permission inquiry and page-related waits retain the normal host checks.
