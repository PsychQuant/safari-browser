# local-record-validation Specification

## Purpose

Validate required strings and representable dates from local Safari records consistently across time zones.

## Requirements

### Requirement: Efficient local record validation

Row validation SHALL preserve the original nonblank string and the existing finite, four-digit Gregorian date bounds, including near time zone transitions.

#### Scenario: Efficient local record validation

- **WHEN** rows contain Unicode whitespace, nonfinite instants or values at both date boundaries
- **THEN** results match the previous Foundation implementation for all tested time zones.

<!-- @trace
source: idd-641-local-validation
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/LocalValidationTests.swift
  - Sources/SafariBrowser/Utilities/SchemaDiagnostics.swift
-->
