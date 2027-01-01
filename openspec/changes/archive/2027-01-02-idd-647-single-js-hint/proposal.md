## Why

JSCommand 的外層 runLargePath 建立一次 .large 提示以判斷 codeRuns，內層又以相同程式碼重跑一次以選擇包裝形式。每次都建立新 JSContext。 (#647)

## What Changes

- 同一命令只計算一次提示，將結果交給內層使用，讓執行證據與選擇包裝的依據一致。維持跨請求隔離、過長輸入、語法錯誤、導頁與不得重播的規則。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `js-syntax-hints` — One syntax probe per large request

## Impact

ResultSlotCommandTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
