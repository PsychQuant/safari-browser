## Why

實測 Swift -O 搜尋 8 KiB 資料尾端的 LF，Data.firstIndex(of:) 約 17.45 微秒，受資料長度限制的 memchr 約 0.15 微秒。相同搜尋也出現在 daemon 兩端與 MCP 的讀取、寫入檢查。 (#632)

## What Changes

- 共用單一有界 LF 搜尋，保留非零起點、先前已掃描範圍與所有訊息界線。比較空輸入、嵌入 NUL、切片和大型訊息的搜尋結果與成本。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `line-framing` — Bounded line feed search

## Impact

LineFeedTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
