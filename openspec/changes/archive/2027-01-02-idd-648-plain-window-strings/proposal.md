## Why

AppleScriptSourceForm.Parser.string 即使字串沒有跳脫符號，也會把整段先複製到空陣列才解碼。合成 1,000 筆網址的測試顯示可省下約四成解析時間。 (#648)

## What Changes

- 未遇跳脫時直接解碼原切片，保留引號、反斜線、Unicode、空字串與無效跳脫錯誤位置。比較含跳脫與未跳脫輸入。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### Modified Capabilities

- `window-enumeration` — Decode plain enumeration strings directly

## Impact

AppleScriptSourceFormTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
