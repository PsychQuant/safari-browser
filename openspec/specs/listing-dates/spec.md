# listing-dates Specification

## Purpose

Render dates consistently across history, download and PDF listings while keeping each invocation’s time zone and missing-date representation.

## Requirements

### Requirement: Per-listing date formatting

Text listings and PDF JSON listings SHALL reuse date formatters within a call and preserve each invocation’s time zone.

#### Scenario: Per-listing date formatting

- **WHEN** dates repeat across rows, with a missing date and separate time zones
- **THEN** formatted values remain identical and no formatter is shared between invocations.

<!-- @trace
source: idd-626-listing-dates
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Utilities/ListingDates.swift
  - Sources/SafariBrowser/Commands/HistoryCommand.swift
  - Sources/SafariBrowser/Utilities/PDFCacheFormat.swift
  - Sources/SafariBrowser/Commands/DownloadsCommand.swift
  - Tests/SafariBrowserTests/ListingDateTests.swift
-->
