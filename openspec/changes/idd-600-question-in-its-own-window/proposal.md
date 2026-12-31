# Proposal: idd-600-question-in-its-own-window

## Why

A page with unsaved changes can ask whether to leave it. An agent that clicks a link there gets no answer, and `dialog list --window-id W` said only that the window could not be read (#600). Measured on macOS 27.4: Safari shows the question as a window of its own, with the subrole of a dialog. Apple events do not list that window. The window of the page stays in the list for Accessibility, but cannot be read whole. The question can be read and answered with the id of its own window, and nothing said which one that is.

## What Changes

- `dialog list` and `dialog dismiss` with a scope that could not be read name such a window by its id, with the command that reads it.
- The warning about a script that did not answer gives a command that also works with a preferred profile.
- After such a question was answered, `dialog dismiss` says that its window is gone, in place of "could not re-check", and names another window that has a dialog then.
- With the preferred profile switched off, `dialog list` suggests commands that keep it off.

## Non-Goals

- Which page a question belongs to is not guessed, and nothing is pressed for a scope that could not be read.

## Impact

- Affected specs: `scoped-dialog-inspection`, `global-dialog-inspection`
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/Utilities/BlockingDialogGate.swift, Sources/SafariBrowser/Utilities/WindowDialogObservation.swift, Sources/SafariBrowser/Utilities/PreferredProfile.swift, Tests/SafariBrowserTests/IncompleteDialogListingTests.swift, README.md, CHANGELOG.md

Refs #600
