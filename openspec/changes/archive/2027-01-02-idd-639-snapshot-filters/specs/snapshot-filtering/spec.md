## ADDED Requirements

### Requirement: Filter before layout reads

Interactive snapshots SHALL apply depth before layout and avoid redundant style lookups without changing visible references.

#### Scenario: Filter before layout reads

- **WHEN** a compact scan includes deeply nested and hidden controls
- **THEN** discarded nodes require no geometry reads and retained references have their original order.
