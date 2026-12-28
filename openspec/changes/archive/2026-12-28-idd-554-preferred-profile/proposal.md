## Why

A Safari with windows of more than one profile can show pages of other people. A command without `--profile` acts on the window in front, whoever it belongs to, and the flag has to be remembered for each command. There is no place where a person can say once which profile the commands are meant for (#554).

## What Changes

- A preferred profile: the variable `SAFARI_BROWSER_PROFILE`, else `profile` in `~/.config/safari-browser/config.json`. Every command that accepts `--profile` uses it when the flag is not given.
- A profile without a window, and a setting that cannot be used, stop the command. It does not go on in another profile.
- A script keeps to the profile, also in steps that name a tab of their own.
- `safari-browser config` shows what is set and where.
- Without a setting nothing changes.

## Capabilities

### New Capabilities

- `preferred-profile`: where the preferred profile is set, what it does to a command and a script, and how it is shown

### Modified Capabilities

- `document-targeting`: what a command without target flags does under a preferred profile
- `script-exec`: a step with a target flag of its own keeps to the profile of the run under a preferred profile
- `pdf-cache`: a preferred profile says where the tab is looked for, and is not refused
- `scoped-dialog-inspection`: `dialog list` and `dialog dismiss` use the preferred profile

## Impact

- Affected specs: preferred-profile, document-targeting, script-exec, pdf-cache, scoped-dialog-inspection
- Affected code:
  - New: Sources/SafariBrowser/Utilities/PreferredProfile.swift, Sources/SafariBrowser/Commands/ConfigCommand.swift, Tests/SafariBrowserTests/PreferredProfileTests.swift
  - Modified: Sources/SafariBrowser/Commands/TargetOptions.swift, Sources/SafariBrowser/Commands/DialogScope.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/PDFCacheCommand.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Utilities/CLIExecution.swift, Sources/SafariBrowser/SafariBrowser.swift, README.md, CLAUDE.md, CHANGELOG.md
  - Removed: (none)
