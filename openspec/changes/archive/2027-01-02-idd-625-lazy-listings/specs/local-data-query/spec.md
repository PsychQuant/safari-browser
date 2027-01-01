## ADDED Requirements

### Requirement: Lazy listing presentation

JSON output SHALL skip all text row construction. Text output SHALL skip JSON encoding.

#### Scenario: Lazy listing presentation

- **WHEN** a listing is emitted in one format
- **THEN** only the requested formatter runs and empty text has no legend.
