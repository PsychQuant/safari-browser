# subprocess-output Specification

## Purpose

TBD - created by archiving change 'idd-627-stdout-ending'. Update Purpose after archive.

## Requirements

### Requirement: Subprocess output suffix handling

Decoded successful subprocess output SHALL retain the exact behavior of the prior LF end-anchor replacement.

#### Scenario: Subprocess output suffix handling

- **WHEN** a reply ends in consecutive or mixed line terminators
- **THEN** the same bytes are returned without scanning the entire common-case reply with a regex.

<!-- @trace
source: idd-627-stdout-ending
updated: 2027-01-02
code:
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ProcessOutputEndingTests.swift
-->
