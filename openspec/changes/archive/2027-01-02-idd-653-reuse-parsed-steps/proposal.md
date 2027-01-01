## Why

ExecCommand.execute 已驗證並取得 steps，接著 route 又解析原文。帶標記且回到本機執行時，提示還可能再解析一次。 (#653)

## What Changes

- 直接傳遞已解析步驟，保留無效輸入在任何執行前失敗、步數上限、節奏設定、daemon 支援範圍及標記提示。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### Modified Capabilities

- `script-exec` — Reuse validated exec steps

## Impact

ExecPathParityTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
