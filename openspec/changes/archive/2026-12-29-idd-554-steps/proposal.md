## Why

A review of the preferred profile (#554) found cases in which a command could still act in another profile. The profile was written into the words of a script's step before the script's values were in them, so a name could be replaced, could land behind a `--`, or could be missed by a step that gets its target flag from a value. A setting that cannot be used counted as none for the steps in the daemon. `pdf-cache get` took the address from a tab of the preferred profile and the PDF from the cache of the default one. A broken folder of the settings file counted as no file.

## What Changes

- The process of each step gets the profile in its environment, and the words of the step stay as the script has them.
- `pdf-cache get` refuses a tab under a preferred profile, as it refuses `--profile`.
- A settings file whose folder is broken, a pipe, a file of more than 64 KB and a blank name are settings that cannot be used.
- The line that says where the profile is set comes for the steps of a script and for an empty `documents` too.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `preferred-profile`: what a script hands to its steps, what cannot be used, and `pdf-cache`
- `pdf-cache`: a tab is refused under a preferred profile

## Impact

- Affected specs: preferred-profile, pdf-cache
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/PreferredProfile.swift, Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Commands/PDFCacheCommand.swift, Sources/SafariBrowser/Commands/DocumentsCommand.swift, Sources/SafariBrowser/Commands/DialogScope.swift, README.md, CLAUDE.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
