## Why

DocumentsCommand 即使完全沒有 profile 也會先替所有列配置 [-] 欄位。相鄰分頁重複跳脫同一個 profile、計算欄寬。兩個清單也會重複處理同一視窗的對話框文字。 (#651)

## What Changes

- 沒有 profile 時略過欄位建構。僅在同次清單內重用相鄰且位元組完全相同的 profile 格式及同一視窗的對話框字尾。保留欄寬、特殊字元、可見性、未知視窗與順序，驗證相鄰及交錯視窗。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### Modified Capabilities

- `document-listing` — Reuse repeated listing fields

## Impact

DialogListingRenderingTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
