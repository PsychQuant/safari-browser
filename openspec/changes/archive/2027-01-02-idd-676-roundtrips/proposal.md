## Why

- 評估讓 wait --for-url 自選較短的檢查間隔，保留 500 ms 預設值 (#674)
- 建立 CLI 到 Safari 的往返基準，區分程序啟動、AppleScript 與網頁執行成本 (#676)
- get text 與 get html 以單次回應區分真正空值和傳輸失敗 (#677)
- 減少 find 點擊與填寫的 Safari 往返，保留分頁鎖定與動作只執行一次的保證 (#678)
- get count 評估把可見性和數量放在同一次頁面讀取 (#709)

## What Changes

Preserve target identity, event ordering, visibility diagnostics and deadlines while lowering page calls. URL-only polling may opt into a shorter interval. Benchmarks must keep payloads private.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-roundtrips` — Page reads and actions

## Impact

FindCommand, GetCommand, WaitCommand. Verify with PageRoundTripTests and related fixtures.
