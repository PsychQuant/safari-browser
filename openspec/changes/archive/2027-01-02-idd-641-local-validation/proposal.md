## Why

SchemaDiagnostics.requiredString 為了判斷欄位是否全空白而先修剪字串。representableDate 即使日期遠離西元年界也逐列建立公曆並查詢年份。兩者都在 history 或 downloads 逐列執行。 (#641)

## What Changes

- 找到第一個非空白純量就停止，回傳未修改的原文。日期只在能確定屬於可輸出年份的範圍內使用快速判斷，年界、無效數值與特殊時區保留原判定。逐筆比對與量測後採用。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `local-record-validation` — Efficient local record validation

## Impact

LocalValidationTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
