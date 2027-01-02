## Why

- daemon 日誌格式化時間戳時重用 ISO8601DateFormatter (#688)
- daemon 日誌避免將遮蔽後的物件重新編碼再解析 (#689)
- URLText 只在可能有使用者資訊或路徑參數時建立掃描索引 (#690)
- daemon logs 提供只讀取最後 N 行的選項，避免為查近況載入整個檔案 (#698)
- 減少 daemon RPC 在內部邊界反覆編碼與解碼大型 params 和 result (#706)
- daemon 編譯快取命中時避免重複查表與不必要的筆數鎖定 (#708)

## What Changes

Preserve redaction, request correlation, exact source keys, cancellation and log order while avoiding repeated serialization. Tail reads are opt-in.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-logging` — Daemon request handling and logs

## Impact

DaemonLog, DaemonClient, URLText, PreCompiledScripts. Verify with Daemon and related fixtures.
