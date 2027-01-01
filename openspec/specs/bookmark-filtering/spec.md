# bookmark-filtering Specification

## Purpose

Select bookmarks by folder and search text while preserving the original order, spelling and duplicate entries.

## Requirements

### Requirement: Avoid redundant bookmark filtering

Unfiltered entries SHALL retain their storage and the folder condition SHALL take precedence over text search.

#### Scenario: Avoid redundant bookmark filtering

- **WHEN** the caller omits filters or combines folder and search terms
- **THEN** the results are identical to the original predicates, including order and duplicates.

<!-- @trace
source: idd-636-bookmark-filter
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/BookmarksCommand.swift
  - Tests/SafariBrowserTests/BookmarkFilteringTests.swift
-->
