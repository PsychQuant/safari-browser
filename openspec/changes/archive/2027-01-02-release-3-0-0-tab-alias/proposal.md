## Why

The warning about `--tab` says that v3.0 removes the flag. v3.0.0 still has it, so the warning would be false.

## What Changes

- The warning says that a later major version removes the flag. The flag works as before.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/TargetOptions.swift, Tests/SafariBrowserTests/TabDeprecationTests.swift, README.md, CHANGELOG.md
