# Proposal: idd-345-tab-with-a-pdf

## Why

While the current tab of a window shows a PDF, each command warned that it could not look for a dialog there, and `dialog list` and `documents` gave no answer for that window (#345). Measured on macOS 27.4: such a tab has no web area. The document stands in a group with the subrole `AXPDFPluginSubrole`, and its text is one level below the deepest one that is looked at. No read failed.

## What Changes

- Both walks leave that group out, as they leave out the web area of a page.

## Non-Goals

- The depth and the number of elements that are looked at stay as they are.

## Impact

- Affected specs: `global-dialog-inspection`, `blocking-dialog-probe`
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogCandidate.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/BoundedDialogProbe.swift, Tests/SafariBrowserTests/DialogTreeScannerTests.swift, Tests/SafariBrowserTests/BoundedDialogProbeTests.swift, README.md, CHANGELOG.md

Refs #345
