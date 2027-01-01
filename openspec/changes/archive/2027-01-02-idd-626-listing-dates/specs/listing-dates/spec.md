## ADDED Requirements

### Requirement: Per-listing date formatting

Text listings and PDF JSON listings SHALL reuse date formatters within a call and preserve each invocation’s time zone.

#### Scenario: Per-listing date formatting

- **WHEN** dates repeat across rows, with a missing date and separate time zones
- **THEN** formatted values remain identical and no formatter is shared between invocations.
