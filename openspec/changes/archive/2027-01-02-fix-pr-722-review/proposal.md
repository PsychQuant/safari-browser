## Why

The review of pull request 722 found that the new capability `performance-scripts` holds the texts of issues #699 to #705 in place of requirements, that `exec` still reads the answer of the daemon twice (#704), that three functions have no caller any more, and that no test holds the warning about `--tab` in the daemon.

## What Changes

- `performance-scripts` is removed. Two things that a user can see and no specification said are added where they belong: a condition and a value are worked out at their step, and the daemon warns about `--tab` once for a request.
- `exec` reads the answer of the daemon once. An answer that is not an array is the same error as before.
- The functions without a caller are deleted. The test of a paced step in the daemon asks the check that the daemon uses.

## Impact

- Affected specs: script-exec, document-targeting, performance-scripts (removed)
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Exec/StepResult.swift, Sources/SafariBrowser/Utilities/PreferredProfile.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift
