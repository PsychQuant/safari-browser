# local-record-validation Specification

## Purpose

TBD - created by archiving change 'idd-641-local-validation'. Update Purpose after archive.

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
