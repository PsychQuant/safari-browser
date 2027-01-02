## Why

The review of #719 found that most of what it adds has no effect. Its capability `performance-capture` holds the text of the issues: it describes the old code and lists work to do. The branch that leaves the window as it is practically never applies, because the size that `--full` asks for is larger than the window. What does have an effect, 300 ms less when the page is settled at the top, is in no spec (#679).

## What Changes

- `screenshot --full` always resizes the window and restores it, as before #719.
- The spec says exactly when the 300 ms after the scroll are left out.
- The split of the crop that only a benchmark used is gone (#713).
- The capability `performance-capture` is removed.

## Capabilities

### Modified Capabilities

- `screenshot`: when `--full` waits after the scroll to the top

### Removed Capabilities

- `performance-capture`

## Impact

- Affected specs: screenshot, performance-capture
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Sources/SafariBrowser/Utilities/ImageCropping.swift, Tests/SafariBrowserTests/CaptureReadinessTests.swift
