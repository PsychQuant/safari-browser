## Why

The sixth review of #387 found that a test for a missing window does not look for the pages of the profile that was given, that the reports about a profile after a press are not tested, and that some texts left out an option.

## What Changes

- The test for a missing window looks for any address in the error.
- After a press in a profile, no dialog and two dialogs are tested. Each window of a profile is asked for its id again, and a test holds it.
- The error for a missing window, the README and the changelog name the options they left out.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `scoped-dialog-inspection`: what is said about a profile after the press

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code:
  - Modified: Tests/SafariBrowserTests/DialogScopeTests.swift, Tests/SafariBrowserTests/ScopedDialogInspectionTests.swift, Sources/SafariBrowser/Utilities/Errors.swift (text)
  - New: (none)
  - Removed: (none)
