## ADDED Requirements

### Requirement: Valid resources for the ranged PDF fixture

The synthetic linearized test fixture SHALL provide page resources and pass qpdf without suppressing repair warnings.

#### Scenario: Valid resources for the ranged PDF fixture

- **WHEN** the 200-page PDF is linearized and served to WebKit over byte ranges
- **THEN** no resource repair is needed and the existing whole-file assertions pass.
