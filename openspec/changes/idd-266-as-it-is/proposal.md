## Why

Three parts of the specifications described something the program does not do: a catalog of scripts in the daemon that no command used (#266), four promises about the slot of a large result (#284), and a capture by rectangle in `screenshot` (#382). The maintainer decided on 2026-12-24 that the texts follow the program.

## What Changes

- The catalog of named AppleScript templates and its tests are removed. The requirement says that the daemon compiles what it receives.
- A slot that was made without a clock is stamped by the first read after the clock is back; `u` is a number, not a finite one; the promise about other properties holds while the page has not replaced two built-in functions.
- `screenshot` captures a window by its number. What was never tried, a minimized window or one on another Space, is no longer promised.

## Impact

- Affected specs: persistent-daemon, js-execution, screenshot, non-interference
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/PreCompiledScripts.swift, Sources/SafariBrowser/ResultSlot.swift, Sources/SafariBrowser/Commands/ScreenshotCommand.swift, CLAUDE.md, CHANGELOG.md, Tests/SafariBrowserTests/PreCompiledScriptsTests.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, Tests/SafariBrowserTests/ResultSlotRetentionTests.swift
