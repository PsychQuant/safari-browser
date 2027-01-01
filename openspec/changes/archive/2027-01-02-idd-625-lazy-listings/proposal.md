## Why

LocalDataOutput.emit 的 textRows 是預先求值的陣列。history、downloads、bookmarks、cloud-tabs 的 JSON 查詢仍會逐列格式化、跳脫甚至建立日期格式器。 (#625)

## What Changes

- 延後產生文字列，讓 JSON 模式不執行文字格式化。測試兩種輸出各自只執行一次所需工作並保留空清單、錯誤及圖例行為。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### Modified Capabilities

- `local-data-query` — Lazy listing presentation

## Impact

LocalDataTextBoundaryTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
