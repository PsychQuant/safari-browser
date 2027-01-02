## Why

- screenshot --full 依捲動與視窗就緒狀態提早擷取，保留還原與逾時保護 (#679)
- screenshot --element 與 --content-only 評估先裁切再編碼，避免完整 PNG 落地後重編 (#713)

## What Changes

Bound readiness checks and avoid redundant image encoding where equivalent window-only capture can be demonstrated. Restore the original window and scroll state.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-capture` — Window capture readiness

## Impact

ScreenshotCommand, ImageCropping. Verify with Screenshot and related fixtures.
