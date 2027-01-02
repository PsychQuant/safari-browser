## Why

- MCP JSON 尾逗號檢查改用連續位元組掃描 (#691)
- MCP JSONValue 減少字串陣列逐項嘗試多種錯誤型別的成本 (#692)
- MCP 超出回應上限時避免先建完整雙份文字或 Base64 回應 (#693)
- MCP 工具目錄建立時預先完成引數分組與允許鍵集合 (#707)

## What Changes

Reduce repeated input work and bound response construction while preserving wire semantics, valid arguments and errors.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-mcp` — MCP request processing

## Impact

MCPToolCatalog, JSONValue, MCPSession. Verify with MCP and related fixtures.
