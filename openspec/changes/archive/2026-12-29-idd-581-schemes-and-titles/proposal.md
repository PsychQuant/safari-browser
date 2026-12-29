## Why

A review of the texts of a page in errors (#581) found two that still reached the terminal as they were: the scheme of an address that `save-image` does not take, which stood in the error beside the escaped address, and the titles of windows that `screenshot` cannot tell apart. A check of a script also doubled the backslash of each escape.

## What Changes

- The scheme of an address is escaped where the error of `save-image` names it.
- The titles in the error about windows that cannot be told apart are escaped.
- A check of a script quotes the error of its code with each escape as it is.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `js-execution`: two more texts of a page, and a check of a script

## Impact

- Affected specs: js-execution
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/TerminalText.swift, Sources/SafariBrowser/Exec/StepCheck.swift, Sources/SafariBrowser/SafariBridge.swift
  - New: (none)
  - Removed: (none)
