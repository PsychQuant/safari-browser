## Why

The review of #360 found that `open <url> --profile P` made a second tab when the page was open both in another Space and in the current one, or in the very window that got the new tab, and that two other specifications of the gradient did not know what `--profile` does.

## What Changes

- Among several matching tabs, one that is not in another Space comes first, and the tab that a window shows comes before an earlier one.
- A page that is open in the window that would get the new tab is focused there.
- The Space of a window is asked by its id.
- The gradient names both exceptions in `non-interference` and `human-emulation`.

## Impact

- Affected specs: navigation, non-interference, human-emulation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, CHANGELOG.md
