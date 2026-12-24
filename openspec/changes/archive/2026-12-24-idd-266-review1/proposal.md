## Why

The first review of #266, #284 and #382 found sentences that still say more than the program does: two `snapshot` requests are not always compiled once, because a script that names a result slot is new in every call, and a window is matched by its name only when several have the same bounds.

## What Changes

- The scenario about compiling once is about the same source.
- The sentence about finding the window names both cases, and says that attached windows are captured as well.
- The tests of the examples look at what the program does: the second request compiles nothing, `screencapture` gets the arguments, and two slots are in one page.

## Impact

- Affected specs: persistent-daemon, screenshot
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Tests/SafariBrowserTests/PreCompiledScriptsTests.swift, Tests/SafariBrowserTests/PerformanceDaemonTimingTests.swift, Tests/SafariBrowserTests/DaemonServeLoopTests.swift, Tests/SafariBrowserTests/ScreenshotCaptureArgumentsTests.swift, Tests/SafariBrowserTests/ResultSlotRetentionTests.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, README.md, docs/operation-paths.md
