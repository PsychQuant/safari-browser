## Why

Without window ids, `js --profile P` counted the number of a window within the profile twice (#482). `js --window 1 --tab-in-window 2 --profile P` ran the code in another window of the profile, and `--large` and `--output` compared the address of another window.

## What Changes

- A number that was resolved within the profile is used as it is.

## Impact

- Affected specs: js-execution
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, CHANGELOG.md
  - New: Tests/SafariBrowserTests/JSWithoutWindowIDTests.swift
