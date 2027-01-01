## ADDED Requirements

### Requirement: Single validation path for simple step fields

Parsed strings and string arrays SHALL reach the same strict schema validator without a JSON round trip. Other objects SHALL retain the established decoder path.

#### Scenario: Single validation path for simple step fields

- **WHEN** a script mixes plain fields, string arrays, nested checks and invalid steps
- **THEN** values, unknown-key errors, failing step indices and step limits remain unchanged.
