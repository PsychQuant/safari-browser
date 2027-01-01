## ADDED Requirements

### Requirement: Decode plain enumeration strings directly

The parser SHALL decode unescaped strings from their original UTF-8 slice and preserve escaped-string and byte-offset semantics.

#### Scenario: Decode plain enumeration strings directly

- **WHEN** plain and escaped titles appear together in a list
- **THEN** all decoded strings and malformed escape offsets agree with the original grammar.
