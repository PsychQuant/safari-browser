## Why

The second review of #283 and #244 found that a `js` step fails when Safari does not say which tab of its window is the current one, while the `js` command goes on in that window; and that its error leaves out the profile then. A step with a `--window` of its own wrote a note that is not true for `js`. The test of a step that takes another tab did not take another one, and had no secret in it. The specification said that the errors of the two paths have the same message, and no longer that a difference of the other commands was not measured. Nothing said that the error of `js`, `wait` and `save-pdf` for a tab that is gone has new words.

## What Changes

- A `js` step goes on or stops as the command does when the current tab of its window cannot be read, with the same error.
- A `js` step does not say that its window is looked up at each step.
- The test of a step with a secret has a secret, and its tab leaves the pattern.
- The specification says what the two paths have in common when a step fails, and how `js`, `wait` and `save-pdf` name a tab that is gone.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: what a `js` step does when the current tab of its window cannot be read, and what the two paths have in common
- `document-targeting`: how `js`, `wait` and `save-pdf` name a tab that is gone

## Impact

- Affected specs: script-exec, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Tests/SafariBrowserTests/ExecJSStepTests.swift, CLAUDE.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
