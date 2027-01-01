## ADDED Requirements

### Requirement: Deferred download presentation

The parser SHALL validate all rows before selecting entries and defer filename extraction until after selection when the limit is at most a quarter of the input.

#### Scenario: Deferred download presentation

- **WHEN** the history contains tied dates, missing dates and invalid rows beyond the limit
- **THEN** the requested prefix and diagnostics are unchanged.
