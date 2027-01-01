# snapshot-filtering Specification

## Purpose

Apply depth and visibility filters to interactive snapshots before reading geometry and assigning element references.

## Requirements

### Requirement: Filter before layout reads

Interactive snapshots SHALL apply depth before layout and avoid redundant style lookups without changing visible references.

#### Scenario: Filter before layout reads

- **WHEN** a compact scan includes deeply nested and hidden controls
- **THEN** discarded nodes require no geometry reads and retained references have their original order.

<!-- @trace
source: idd-639-snapshot-filters
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Tests/SafariBrowserTests/SnapshotFilterTests.swift
-->
