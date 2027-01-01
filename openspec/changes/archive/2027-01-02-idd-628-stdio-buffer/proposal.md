## Why

MCPStdio.ReadState.deliverBufferedFrame 每取出一筆，就以 Data(slice) 重建後面所有未消費資料。大量短訊息會反覆搬移相同的尾端。 (#628)

## What Changes

- 以有界的讀取位置或切片消耗資料。保留輸出獨立性、長度限制、部分訊息、EOF、取消與錯誤行為，量測分割成本。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### Modified Capabilities

- `mcp-cli-facade` — Coalesced input consumption

## Impact

MCPStdioTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
