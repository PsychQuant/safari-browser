## Why

The second review of #495 and #490 found that the test of the errors after the press built them by hand and did not run the command, and that two ways out still ended with a bare timeout: a menu that does not answer, and a page that cannot be opened in the window that was told.

## What Changes

- Both say what is not known and how to find the window.
- The test runs the command into each of the errors.
- A profile name with a quote is quoted for the shell in the command that the error names.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/ProfileWindow.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, Tests/benchmark-performance-test.py, CHANGELOG.md
