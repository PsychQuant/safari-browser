## ADDED Requirements

### Requirement: Unbounded terminal field output

Unbounded rendering SHALL preserve the same escapes without retaining an array of every scalar.

#### Scenario: Unbounded terminal field output

- **WHEN** text contains separators, combining marks, runs of spaces and control characters
- **THEN** unbounded output is byte-identical to rendering with a sufficiently high limit.
