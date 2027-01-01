# pdf-test-fixtures Specification

## Purpose

Exercise WebKit byte-range reads with a valid synthetic PDF that requires no repair before linearization.

## Requirements

### Requirement: Valid resources for the ranged PDF fixture

The synthetic linearized test fixture SHALL provide page resources and pass qpdf without suppressing repair warnings.

#### Scenario: Valid resources for the ranged PDF fixture

- **WHEN** the 200-page PDF is linearized and served to WebKit over byte ranges
- **THEN** no resource repair is needed and the existing whole-file assertions pass.

<!-- @trace
source: idd-661-pdf-fixture-resources
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/TabPDFWebKitTests.swift
-->
