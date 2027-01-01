## Why

macOS answers a permission check for the app that a run was started from. In a background session of Claude Code that can be a program that nobody can add to the list, and whose path changes with every update. Dialogs of a page go unnoticed then (#399), and the person has to help with screenshots (#400).

Measured on 2027-01-01 (macOS 27.4): a run that is its own responsible process is asked about safari-browser itself. Full Disk Access, which safari-browser has, works there. The right to control Safari can be read without a dialog. A process whose starter has ended becomes responsible for itself. Starting one more process takes about a hundredth of a second.

## What Changes

- A run uses the permissions of safari-browser itself when what started it has no Accessibility, and only when nothing else is lost and nothing can raise a dialog later. That needs Full Disk Access too.
- `setup` asks for safari-browser itself, and for the right to control Safari and System Events as well.
- `setup --check` shows what the starter has, what safari-browser itself has, and which is used.
- `SAFARI_BROWSER_OWN_GRANT=off` switches it off.

## Non-Goals

- A line on stderr for each run about whose permissions are used: `setup --check` answers that. Output that comes with every command hides what matters.
- Asking for a permission from any other command than `setup`.
- Asking for Full Disk Access: macOS has no request for it.

## Capabilities

### New Capabilities

- `permission-attribution`: whose permissions a run uses, and how they are asked for

### Modified Capabilities

- `blocking-dialog-probe`: `setup --check` names the responsible process when macOS tells it

## Impact

- Affected specs: permission-attribution, blocking-dialog-probe
- Affected code: Sources/SafariBrowser/Utilities/OwnGrant.swift, Sources/SafariBrowser/SafariBrowser.swift, Sources/SafariBrowser/Commands/SetupCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Utilities/ProfileWindow.swift, Sources/SafariBrowser/Utilities/ProcessOrigin.swift, README.md, docs/operation-paths.md, CHANGELOG.md
