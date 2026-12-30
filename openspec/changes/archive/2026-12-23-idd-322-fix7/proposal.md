## Why

The list of places that show a tab's address shortened gained the warning of `open` (#322), but no scenario and no test said what that warning shows.

## What Changes

- A scenario and its test for the address of a PDF that carries a signature in its query.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Tests/SafariBrowserTests/OpenFromPDFTests.swift
