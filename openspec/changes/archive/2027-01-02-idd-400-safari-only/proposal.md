## Why

`setup` said that a dialog would appear for Accessibility. On macOS 27.4 none does, so a person waited for nothing (#400). Measured on 2027-01-01 (macOS 27.4):

- A request for all applications is dropped by macOS for a program without an entitlement that Apple hands out.
- A request for Safari alone is refused by a rule of the service, for a bare program and for an app, and raises no dialog either.
- After a request, "+" in System Settings lists safari-browser under "Recently Requested". There, Accessibility can be given for Safari alone.
- With Accessibility for Safari alone, what stays in Safari's own windows works: pages, screenshots, the dialogs of a page, and the panel that prints. The dialog that chooses or saves a file belongs to a process of macOS: `dialog save-pdf` failed there in two of two runs, and left that dialog open; with Accessibility for the whole Mac it worked in two of two.
- A file chooser that a page opened is reported as a dialog that could not be read, and not as no dialog.
- With Accessibility for one application, the question for all applications is also answered with yes, whichever that application is.

## What Changes

- Whether a run has Accessibility is asked about Safari by name, where macOS can answer that.
- `setup` says where to give it, and what Safari alone is enough for.
- `upload --native`, `pdf` and `dialog save-pdf` stop before they start when Accessibility does not cover that dialog, and an inspection that could not read a dialog names this as a possible reason.

## Non-Goals

- Pressing anything in System Settings for the person.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `permission-attribution`: Accessibility is read and asked for Safari alone

## Impact

- Affected specs: permission-attribution
- Affected code: Sources/SafariBrowser/Utilities/AccessibilityTrust.swift, Sources/SafariBrowser/Utilities/OwnGrant.swift, Sources/SafariBrowser/Commands/SetupCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/PdfCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Commands/DialogSavePDFCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Sources/SafariBrowser/Utilities/BoundedDialogProbe.swift, Sources/SafariBrowser/Utilities/NativeUploadSelectionProbe.swift, README.md, CHANGELOG.md
