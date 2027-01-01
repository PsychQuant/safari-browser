## ADDED Requirements

### Requirement: Avoid redundant bookmark filtering

Unfiltered entries SHALL retain their storage and the folder condition SHALL take precedence over text search.

#### Scenario: Avoid redundant bookmark filtering

- **WHEN** the caller omits filters or combines folder and search terms
- **THEN** the results are identical to the original predicates, including order and duplicates.
