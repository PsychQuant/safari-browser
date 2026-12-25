## Why

Eight small issues that the reviews of other pull requests left. A read could lose its result in a daemon when Safari needed seconds to give the address (#541). When `make test` ends a run that hangs, nothing said what the run had been doing (#528), an issue line could be taken for a test, and a reader that had gone was noticed late (#538). The rest are tests that would have missed a mistake, or missed it only after hours (#535, #536, #537, #543), and sentences that say more or less than the program does (#536, #537, #541, #543, #546).

## What Changes

- The time in which a read may still ask whether the page is hidden counts from before the first question to Safari, the one for the address included.
- The last question of `wait --js` does not ask for an address that it does not use.
- The runner of the unit tests lists the processes of a run that it ends for silence, and writes their call stacks to a file.
- The runner takes only the line that starts a test for one, and ends a run at once when its reader has gone and `swift` has closed its output.
- The specification says what a listing does when a window closes, what is read again, and what a hidden page is asked.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `unit-tests`: what is said about a run that is ended, and what starts and ends a test
- `page-visibility`: when the 8 seconds begin, and what the question by itself gives
- `window-enumeration`: a window that closes while it is read, and a name that does not fit the title
- `document-targeting`: where the profile in an error comes from

## Impact

- Affected specs: unit-tests, page-visibility, window-enumeration, document-targeting
- Affected code:
  - Modified: scripts/run-unit-tests.py, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/PageVisibility.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Commands/TargetOptions.swift, Sources/SafariBrowser/Utilities/Errors.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
