## ADDED Requirements

### Requirement: Literal escaping parity

The test suite SHALL compare the exact UTF-8 output of each AppleScript and JavaScript escaping helper against literal replacements.

#### Scenario: Mixed Unicode input

- **WHEN** control characters, line separators, quotes, combining marks and non-ASCII text appear together
- **THEN** each helper preserves the previous byte sequence for its own quoting rules.
