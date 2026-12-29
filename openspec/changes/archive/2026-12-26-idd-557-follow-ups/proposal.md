## Why

The last reviews of #514, #281, #289, #377 and #230 left small things in five issues. One is a file that others can read: `daemon start` creates the log of the daemon with mode 0644, and the daemon does not change it. In the usual folder nobody else can enter; with `--socket-dir` and `--allow-unsafe-socket-dir` the folder can be open to others. The rest are a note, two errors, tests and sentences.

## What Changes

- The log of the daemon is for its owner alone, also one that is there.
- `exec --window N` says once that each step looks for the window itself, when it could not read the id and more than one step uses it.
- The errors about pacing flags have what is needed to follow them.
- Sentences of four requirements say what the program does.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: the mode of the log, and how much of a long result is searched
- `script-exec`: a window whose id could not be read, a condition with `${raw:name}`, the message of a step that wrote nothing on stderr
- `document-targeting`: a pointer to the line that `exec` writes
- `command-pacing`: the two errors, and the numbers of a step with its own pacing

## Impact

- Affected specs: persistent-daemon, script-exec, document-targeting, command-pacing
- Affected code:
  - New: (none)
  - Modified: Sources/SafariBrowser/Commands/DaemonCommand.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Daemon/DaemonLogFile.swift, Sources/SafariBrowser/Utilities/CLIExecution.swift, Sources/SafariBrowser/Utilities/CommandPacing.swift, Sources/SafariBrowser/Utilities/URLText.swift, scripts/stamp-version-test.sh, README.md, CHANGELOG.md
  - Removed: (none)
