## ADDED Requirements

### Requirement: Reuse repeated listing fields

Text listings SHALL avoid constructing unused profile fields and reuse identical adjacent presentation values only within one invocation.

#### Scenario: Reuse repeated listing fields

- **WHEN** adjacent tabs share a window or use canonically equivalent but byte-distinct profile names
- **THEN** each row preserves its own original profile bytes, coordinates, visibility and dialog suffix.
