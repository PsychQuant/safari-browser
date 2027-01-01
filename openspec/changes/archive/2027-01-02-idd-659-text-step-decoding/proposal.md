## Why

外層腳本已經由 JSONSerialization 解碼，ScriptInterpreter.parseScript 仍把每個字典獨立編回 JSON，再以 JSONDecoder 解一次。#653 處理整份腳本的重複解析，這裡處理單次解析內部的每個步驟。 (#659)

## What Changes

- 只對欄位皆為字串或字串陣列的步驟直接組成既有驗證器所需資料。巢狀條件、對話框及其他類型保留原流程。對照既有 Decodable 的成功結果、錯誤及步驟編號，量測短腳本與 1,000 步腳本。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `script-step-decoding` — Single validation path for simple step fields

## Impact

ScriptInterpreterTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
