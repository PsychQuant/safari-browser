## Why

SafariBridge 在解碼每次成功的 stdout 時都用正規表示式搜尋換行，長回應也要掃描全文。既有 ICU 規則有時會移除兩個 LF。 (#627)

## What Changes

- 為常見結尾使用尾端判斷，保留 CRLF、連續換行、其他 Unicode 行分隔與無效 UTF-8 的既有結果。以舊正規表示式逐位元組對照並量測。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `subprocess-output` — Subprocess output suffix handling

## Impact

ProcessOutputEndingTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
