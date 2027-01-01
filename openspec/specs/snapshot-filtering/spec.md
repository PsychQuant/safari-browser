# snapshot-filtering Specification

## Purpose

Apply depth and visibility filters to interactive snapshots before reading geometry and assigning element references.

## Requirements

### Requirement: Filter before layout reads

Interactive snapshots SHALL apply depth before layout and avoid redundant style lookups without changing visible references.

#### Scenario: Filter before layout reads

- **WHEN** a compact scan includes deeply nested and hidden controls
- **THEN** a node beyond the depth limit has neither its style nor its geometry read
- **AND** a node that its display or its visibility excludes has no rectangle read; a node that its size excludes needs that read
- **AND** the references that remain have their original order

#### Scenario: Elements without an offset parent

- **WHEN** a scan without `--compact` meets elements whose `offsetParent` is null
- **THEN** one that is neither `fixed` nor `sticky` is left out, and an `input` stays

<!-- @trace
source: idd-639-fix1
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/SnapshotFilterTests.swift
-->
