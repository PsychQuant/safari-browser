# download-selection Specification

## Purpose

Select the newest eligible downloads for a requested limit while retaining validation diagnostics for the entire history.

## Requirements

### Requirement: Deferred download presentation

The parser SHALL validate all rows before selecting entries and defer filename extraction until after selection when the limit is at most a quarter of the input.

#### Scenario: Deferred download presentation

- **WHEN** the history contains tied dates, missing dates and invalid rows beyond the limit
- **THEN** the requested prefix and diagnostics are unchanged.

<!-- @trace
source: idd-637-download-selection
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/DownloadsCommand.swift
  - Tests/SafariBrowserTests/DownloadSelectionTests.swift
-->
