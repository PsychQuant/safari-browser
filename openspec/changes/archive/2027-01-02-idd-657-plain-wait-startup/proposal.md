## Why

wait 0 沒有目標、網址或 JavaScript，只會呼叫計時器。現有啟動流程仍會決定應採用哪個程序的權限。相同 release 執行檔交替量測 11 次，預設約 131 ms，單次使用專案既有的 off 診斷開關約 82 ms。結果受主機負載影響。 (#657)

## What Changes

- 只將命令列恰為 wait 加一個有效十進位毫秒值的情境列為不需權限。保留其餘輸入、網址、JS、目標與所有 Safari 操作的權限流程，不變更系統權限或永久設定。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### Modified Capabilities

- `permission-attribution` — Permission-free fixed delay

## Impact

OwnGrantTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
