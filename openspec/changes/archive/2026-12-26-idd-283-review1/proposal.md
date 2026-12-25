## Why

The first review of #283 and #244 found that a `js` step in the daemon warns now about a hidden page, as the command does, while the specification, the README and the changelog said that such a step does not; that a tab which closes during a step gave an error with every open tab of every profile in it, which the command does not list; and that a step with a secret no longer said which tab it took when `--first-match` had to choose again. The test of code that fails did not look at what was thrown, no test held that the newlines at the ends of a value are lost, and two sentences of the specification and one of the changelog were not right.

## What Changes

- The specification, the README and the changelog say that a `js` step warns about a hidden page.
- The error of a tab that is gone names the tab as it was given, in a step as in the command.
- A step with a secret says which tab it took when `--first-match` chooses again.
- The specification says which two differences between a step and the command stay.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `page-visibility`: a `js` step in the daemon warns
- `script-exec`: what a `js` step says on stderr, how it names a tab that is gone, and which two differences stay

## Impact

- Affected specs: page-visibility, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Tests/SafariBrowserTests/ExecJSStepTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
