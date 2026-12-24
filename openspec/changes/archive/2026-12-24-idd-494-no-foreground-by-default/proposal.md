## Why

Opening a page brought Safari to the front and put the new page in place of the one the person was reading. An upload took the keyboard as soon as Accessibility was granted once. The maintainer decided that what a person is doing comes before every other default (#494, and #350 for `--new-tab`).

## What Changes

- **BREAKING**: without a flag no command activates Safari, raises a window, or puts another tab in place of the current one of the front window. `tab <N>`, `tab focus` and `close` still change what the front window shows, because that is what they are told to do.
- **BREAKING**: `open` and `tab new` make the tab behind the current one and print `--window-id <id> --tab-in-window <n>`. A new window goes behind the one that was in front.
- **BREAKING**: after that, a command that would change a page and names no tab fails and names those flags; one that reads says which tab it reads. This holds for 30 minutes, while the tab is there and is not the one in front.
- **BREAKING**: `upload` goes through JavaScript whatever is granted. The file dialog needs `--native` or `--allow-hid`.
- `--foreground` on `open` and `tab` shows the page as before. Its help, and that of `--native`, says that an agent should ask the person first.
- `close` closes a tab behind the current one where it is.
- `non-interference` comes before `human-emulation` where the two disagree.

## Non-Goals

- `pdf` still needs the front and the keyboard, with `--allow-hid`.
- A command that names no tab still acts on the tab in front when nothing was opened behind it (#287).
- A question to the person in Claude Code before `--foreground` is a hook of the plugin (PsychQuant/psychquant-claude-plugins#246).

## Impact

- Affected specs: non-interference, human-emulation, navigation, tab-management, file-upload, document-targeting
- Affected code:
  - New: Sources/SafariBrowser/Utilities/BackgroundTabs.swift, Tests/SafariBrowserTests/ForegroundTests.swift
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands (every command that takes a target), Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift, README.md, CLAUDE.md, CHANGELOG.md, docs/operation-paths.md, the live tests in Tests
