# js-syntax-hints Specification

## Purpose

Choose JavaScript wrapper forms without executing the submitted source and keep the evidence used for navigation handling consistent with that choice.

## Requirements

### Requirement: One syntax probe per large request

Large and output-file commands SHALL share one request-local syntax result between execution evidence and wrapper selection. No user source SHALL be executed by the probe.

#### Scenario: One syntax probe per large request

- **WHEN** one command submits a large expression, statement or unrecognized form
- **THEN** the hint is computed once and the established attempt order and navigation evidence remain unchanged.

<!-- @trace
source: idd-647-single-js-hint
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Tests/SafariBrowserTests/ResultSlotCommandTests.swift
-->
