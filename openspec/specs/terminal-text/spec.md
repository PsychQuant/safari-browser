# terminal-text Specification

## Purpose

TBD - created by archiving change 'idd-635-terminal-fields'. Update Purpose after archive.

## Requirements

### Requirement: Unbounded terminal field output

Unbounded rendering SHALL preserve the same escapes without retaining an array of every scalar.

#### Scenario: Unbounded terminal field output

- **WHEN** text contains separators, combining marks, runs of spaces and control characters
- **THEN** unbounded output is byte-identical to rendering with a sufficiently high limit.

<!-- @trace
source: idd-635-terminal-fields
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/TerminalFieldTests.swift
  - Sources/SafariBrowser/Utilities/TerminalText.swift
-->
