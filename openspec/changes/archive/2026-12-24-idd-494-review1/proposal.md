## Why

The first review of "Safari stays in the background" (#494) found ways in which a command without a target still changed the page of the person: `open --replace-tab`, a page that the person had open before, a tab that Safari did not answer about, and a note that pointed at another tab after `close`.

## What Changes

- One note for each window, and only the last one counts. A command is let through when Safari says that this tab is in front, and not otherwise.
- `open --replace-tab`, `wait --js` and the marker of an `exec` run are covered.
- `--foreground` always brings Safari to the front and prints the flags.
- `upload --js` with `--native` or `--allow-hid` is a usage error.

## Impact

- Affected specs: non-interference, human-emulation, navigation, file-upload
- Affected code: Sources/SafariBrowser/Utilities/BackgroundTabs.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/CloseCommand.swift, Sources/SafariBrowser/Commands/TabCommand.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift, channel/channel.ts
