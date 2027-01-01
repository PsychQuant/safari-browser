## Why

TerminalText.escaped 對每個 Unicode 純量產生 String、計數、放進陣列再 joined。未設定長度上限的清單與擷取文字不需要回退截斷點。 (#635)

## What Changes

- 未設上限時直接累積輸出，保留控制字元、引號、反斜線、欄位分隔與對話框規則。以同一份資料核對輸出和速度，不改變有上限時的截斷。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `terminal-text` — Unbounded terminal field output

## Impact

TerminalFieldTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
