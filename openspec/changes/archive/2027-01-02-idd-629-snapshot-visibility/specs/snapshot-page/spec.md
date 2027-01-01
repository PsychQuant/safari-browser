## ADDED Requirements

### Requirement: Single visibility check per visited element

A page scan SHALL check the scope root and each visited child only once for visibility.

#### Scenario: Single visibility check per visited element

- **WHEN** visible and hidden containers wrap interactive descendants
- **THEN** the visible references keep their order and hidden subtrees stay excluded without a second style query.
