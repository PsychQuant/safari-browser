# Proposal: idd-302-save-pdf-through-the-print-panel

## Why

A page that calls `window.print()` opens the panel that prints, and some systems give a report in no other way. An agent could only cancel the panel, or press "列印" without knowing which printer it went to; saving as a PDF needed the person (#302). On macOS 27.4 every control of the panel can be used through Accessibility, without a key and without bringing Safari to the front.

## What Changes

- New: `dialog save-pdf <path>` saves the page through the "PDF" menu of the panel.
- New: `dialog list --printer` shows the printer. It is not shown otherwise, because its name can have an address of the network in it.
- The panel that saves, over the one that prints, is read and cancelled as a panel of its own. Before, the look was incomplete, and the warning of another command could name the folders and files in it.

## Non-Goals

- The "列印" button is not pressed. The warning that #302 asked for before it is not needed any more, since `dialog dismiss` refuses it (#386).
- No folder is chosen in the panel, and no other item of the "PDF" menu is used.
- Nothing opens the panel: a page that does not print itself is not covered (#102).

## Capabilities

### New Capabilities

- `print-panel-pdf`: saving a page that printed itself as a PDF, and the printer.

### Modified Capabilities

- `global-dialog-inspection`: a panel that saves over the one that prints.

## Impact

- Affected specs: `print-panel-pdf`, `global-dialog-inspection`
- Affected code:
  - New: Sources/SafariBrowser/Commands/DialogSavePDFCommand.swift, Sources/SafariBrowser/Utilities/PrintPanelPDF.swift, Tests/SafariBrowserTests/PrintPanelPDFTests.swift
  - Modified: Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/BoundedDialogProbe.swift, Sources/SafariBrowser/Utilities/NativePanel.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/NativePanelTests.swift, Tests/SafariBrowserTests/DialogCommandTests.swift, Tests/Fixtures/mcp-tool-names.txt, README.md, CHANGELOG.md, docs/operation-paths.md

Refs #302
