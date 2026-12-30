## Why

A command resolves its target more than once, and the later resolutions dropped part of what the user asked for (#233). `screenshot` did not count `--url-exact`, `--url-endswith`, `--url-regex` or `--profile` alone as a target and captured the front window; its page steps resolved again without `--first-match` and failed after the capture. `get text` read whatever page the resolved tab showed by then, with no check.

## What Changes

- `screenshot`: every targeting flag, `--profile` alone included, picks the window that is captured; the page steps reuse that resolution.
- `get text` without a selector checks the URL of a tab resolved from a URL pattern just before the text is read (in the same script, except for `--url-regex`), and looks the tab up once more as the JavaScript reads do.
- `get text`, `get html` and the element read of `save-image` pass `--first-match` to that second lookup, which names the tab it picked when several still match.
- One list of the URL flags, `TargetOptions.hasURLFlag`.

## Non-Goals

- `close`, `pdf`, native `upload` and the position of the captured window during the command (#353).
- A check that is atomic with the read: Safari has no such primitive.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: one requirement added.
- `screenshot`: "Screenshot command accepts full TargetOptions" rewritten.

## Impact

- Affected specs: `document-targeting`, `screenshot`
- Affected code:
  - Modified: `Sources/SafariBrowser/SafariBridge.swift`, `Sources/SafariBrowser/Commands/ScreenshotCommand.swift`, `Sources/SafariBrowser/Commands/GetCommand.swift`, `Sources/SafariBrowser/Commands/SaveImageCommand.swift`, `Sources/SafariBrowser/Commands/TargetOptions.swift`, `Sources/SafariBrowser/Commands/OpenCommand.swift`, `Sources/SafariBrowser/Commands/TabCommand.swift`, `Sources/SafariBrowser/Commands/TabsCommand.swift`, `Sources/SafariBrowser/Commands/WaitCommand.swift`, `CHANGELOG.md`, `CLAUDE.md`
  - New: `Tests/SafariBrowserTests/ResolvedReadGuardTests.swift`
  - Removed: (none)
