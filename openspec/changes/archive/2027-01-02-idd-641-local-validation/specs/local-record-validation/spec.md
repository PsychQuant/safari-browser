## ADDED Requirements

### Requirement: Efficient local record validation

Row validation SHALL preserve the original nonblank string and the existing finite, four-digit Gregorian date bounds, including near time zone transitions.

#### Scenario: Efficient local record validation

- **WHEN** rows contain Unicode whitespace, nonfinite instants or values at both date boundaries
- **THEN** results match the previous Foundation implementation for all tested time zones.
