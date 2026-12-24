## Why

The sixth review of #494 found that the example of `open --replace-tab` was tested with a flag that it does not have, that nothing tested the note for a page in another Space, and that some texts said more or less than is so.

## What Changes

- Tests for `--replace-tab` without `--foreground`, for a page that was found in another Space, and for the two entries of the help that advise `--allow-hid`.
- The help of `--foreground`, the README and two specifications say what happens. No other change of the program.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `non-interference`: an `open` that a flag sent to a tab leaves no note
- `e2e-tests`: the navigation test opens its page with `--foreground`

## Impact

- Affected specs: non-interference, e2e-tests
- Affected code:
  - Modified: Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, Tests/SafariBrowserTests/ForegroundTests.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/TargetOptions.swift (help), README.md
  - New: (none)
  - Removed: (none)
