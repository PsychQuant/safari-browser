## Why

既有基準中三筆 wait 0 在未使用 daemon 的 exec 路徑會啟動三個子程序。等待本身不需操作 Safari。#247 已涵蓋 daemon 內的等待，這裡只處理本機路徑。 (#654)

## What Changes

- 只處理無目標、單一合法毫秒引數的本機 wait，沿用既有時間換算、取消與輸出行為。啟用程序追蹤時保留子程序，避免破壞追蹤契約。帶其他旗標、無效引數、網址、JS 或抖動等待仍走原路徑。以實際執行檔比對結果及時間。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### Modified Capabilities

- `wait` — Local fixed-duration waits

## Impact

LocalTimedWaitTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
