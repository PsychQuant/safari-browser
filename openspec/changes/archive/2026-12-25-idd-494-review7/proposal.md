## Why

The seventh review of #494 found no defect in the program. Two requirements said that they cannot be checked, although they can, and three tests did not look at all that their example says.

## What Changes

- A test lists every place in the source that presses a key, as the one for places that bring something forward does.
- The test for an upload without a flag sees the file dialog, the one for 5 MB looks at both ways, and the example of a button that fails has the test that lets it fail.
- A new window without an id is tested after an earlier page was noted. The note on stderr says that later commands are not stopped because of this page.
- The short description of `pdf` says to ask the person first.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `non-interference`: the places that press keys, and what a window without an id leaves noted
- `e2e-tests`: the navigation test is the check of its requirement
- `document-targeting`: what a command that only reads does after `open`

## Impact

- Affected specs: non-interference, e2e-tests, document-targeting
- Affected code:
  - Modified: Tests/SafariBrowserTests/ForegroundTests.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, Tests/SafariBrowserTests/FileDialogConfirmationPolicyTests.swift, Tests/SafariBrowserTests/E2E/E2ETests.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/PdfCommand.swift (texts)
  - New: (none)
  - Removed: (none)
