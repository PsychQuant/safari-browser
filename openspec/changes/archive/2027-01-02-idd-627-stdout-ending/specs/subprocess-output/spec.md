## ADDED Requirements

### Requirement: Subprocess output suffix handling

Decoded successful subprocess output SHALL retain the exact behavior of the prior LF end-anchor replacement.

#### Scenario: Subprocess output suffix handling

- **WHEN** a reply ends in consecutive or mixed line terminators
- **THEN** the same bytes are returned without scanning the entire common-case reply with a regex.
