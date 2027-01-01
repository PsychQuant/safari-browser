# script-step-decoding Specification

## Purpose

Validate text-only and structured script steps under the same schema while retaining the index of a failing step.

## Requirements

### Requirement: Single validation path for simple step fields

Parsed strings and string arrays SHALL reach the same strict schema validator without a JSON round trip. Other objects SHALL retain the established decoder path.

#### Scenario: Single validation path for simple step fields

- **WHEN** a script mixes plain fields, string arrays, nested checks and invalid steps
- **THEN** values, unknown-key errors, failing step indices and step limits remain unchanged.

<!-- @trace
source: idd-659-text-step-decoding
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Exec/ScriptStep.swift
  - Tests/SafariBrowserTests/ScriptInterpreterTests.swift
  - Sources/SafariBrowser/Exec/ScriptInterpreter.swift
-->
