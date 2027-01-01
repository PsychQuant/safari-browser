# file-dialog-confirmations Specification

## Purpose

TBD - created by archiving change 'file-dialog-confirmation-policy'. Update Purpose after archive.

## Requirements

### Requirement: Confirmation traces
File-dialog execution SHALL relay captured stderr on success, failure and timeout without changing stdout or the original error classification. It SHALL drain both pipes concurrently. Relayed traces SHALL escape terminal controls, have a 4096-rendered-scalar bound and explicitly mark truncation. Non-file callers SHALL remain silent unless a writer is requested.

#### Scenario: Successful logged action
- **WHEN** a file-dialog subprocess logs a named confirmation and returns output
- **THEN** the caller receives both the safe stderr trace and the unchanged stdout

---
### Requirement: No replay after dispatch
The file dialog of `upload` SHALL be confirmed by one enabled named Open/Upload button, including the supported Traditional Chinese labels, after checks that Safari is in front and that no sheet is open over the dialog. The panel of `pdf` SHALL be confirmed by the button with the identifier `OKButton` (pdf-export). Lookup, ambiguity, disabled-state, and dispatched-click errors SHALL NOT cause a Return fallback or retry.

#### Scenario: Uncertain press
- **WHEN** click has been dispatched and reports an error
- **THEN** the error is propagated and no additional Return is sent

---
### Requirement: Explicit PDF overwrite
PDF replacement SHALL require --overwrite in addition to --allow-hid. An existing destination without overwrite permission SHALL be rejected before GUI operations. Replacement appearing after that check SHALL also be refused without permission. An authorized replacement SHALL be made by the command itself (verified-pdf-publication), and no panel that asks about it SHALL be answered.

#### Scenario: Destination appears after preflight
- **WHEN** the destination appears after the check and --overwrite was not supplied
- **THEN** it is preserved, and the command fails

---
### Requirement: Native confirmation exception
The non-interference specification SHALL name initial confirmation as part of an authorized native file operation, and SHALL distinguish separate overwrite authorization. What the operation inventory says about a panel SHALL name the version of macOS on which it was measured.

#### Scenario: Evidence boundary
- **WHEN** only construction and subprocess tests have passed
- **THEN** the operation inventory does not claim that the panel was measured
