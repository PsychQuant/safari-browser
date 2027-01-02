# performance-logging Specification

## Purpose

Daemon request handling and logs with bounded work and stable command behavior.

## Requirements

### Requirement: Daemon request handling and logs

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Preserve redaction, request correlation, exact source keys, cancellation and log order while avoiding repeated serialization. Tail reads are opt-in.

#### Scenario: daemon 日誌格式化時間戳時重用 ISO8601DateFormatter (#688)

- **WHEN** DaemonLog.formatEntry、formatOutcome 與 formatDiagnostic 各自在寫入同一格式時建立 ISO8601DateFormatter。啟用日誌時一筆請求可能會寫入多筆事件。
- **THEN** 請在可證明安全的序列化邊界重用，不要跨執行緒共用會改變設定的實例。核對 UTC、毫秒取捨、事件順序與並行輸出，保留既有隱私和錯誤處理。量測啟用日誌下的端到端吞吐量及 p95。

#### Scenario: daemon 日誌避免將遮蔽後的物件重新編碼再解析 (#689)

- **WHEN** DaemonServer.emitLog 將 DaemonLog.redactParams 與 truncateResult 產出的 Data 轉成 String，formatEntry 再轉回 Data、JSONSerialization 解析、放入外層物件重新編碼。一般模式的內層已經有處理過的物件。
- **THEN** 以合成 exec.runScript、大型回應、非首段、無效 JSON、控制字元與含查詢參數的網址做回歸，核對每個欄位與遮蔽結果。測量 JSON 轉換次數、分配量與吞吐量，未實測前不宣稱倍數。

#### Scenario: URLText 只在可能有使用者資訊或路徑參數時建立掃描索引 (#690)

- **WHEN** URLText.removingUserinfo 每次都建立 nextSlash、lastAt 兩個整數陣列；removingPathParameters 也會重建陣列。可在各自函式內對不含 @ 或分號的純量陣列直接回傳。不能跳過 secretsOut、查詢與 fragment 移除、控制字元正規化、長度限制或後續重複遮蔽。
- **THEN** 驗收須比對輸出逐位元組相同，包含巢狀網址、反斜線、組合字元、冪等性和大批特殊資料。確認沒有洩漏，特殊路徑無穩定退步再採用。

#### Scenario: daemon logs 提供只讀取最後 N 行的選項，避免為查近況載入整個檔案 (#698)

- **WHEN** DaemonLogsCommand.run 目前以 String(contentsOfFile:) 讀取整份 UTF-8 日誌才開始輸出。排查最近幾次呼叫時，即使用外部 tail 也要先完整讀取。這是可選查詢的效能改善，不更改預設完整輸出。
- **THEN** 評估 --tail N 或同等功能，從尾端分塊向前找行界，先固定讀取時點的檔案範圍，避免反覆重讀。不得放寬檔案擁有權或遮蔽規則，不寫出額外明文副本。驗證空檔、無尾端換行、UTF-8 跨塊、長行、同時附加、檔案輪替及拒絕存取。以合成大型日誌核對最後 N 行與完整合法輸出的尾端相同，並量測讀取量與峰值記憶體。

#### Scenario: 減少 daemon RPC 在內部邊界反覆編碼與解碼大型 params 和 result (#706)

- **WHEN** DaemonClient.exchange 先解析 params 再放進請求；DaemonServer.ParsedRequest.decode 解析請求再編碼 params。回程 encodeResult 解析 resultData 放入 envelope，client 又將 result 轉回 Data。#689 是日誌處理，本案是即使不記日誌也會發生的傳輸成本。
- **THEN** 驗收包含非 ASCII、跳脫密集、空結果、失敗回覆及上限前後，並比對傳輸量、峰值記憶體及 p95。

#### Scenario: daemon 編譯快取命中時避免重複查表與不必要的筆數鎖定 (#708)

- **WHEN** PreCompiledScripts.CompileCache.compiledLocked 每次先建 Array(source.utf8)，命中後按同一個大鍵取出、改 lastUse、再寫回。cache 的 didSet 也會更新加鎖的計數器，即使項目數完全沒變。#170 要求最多 256 筆、LRU 與按 UTF-8 位元組區分來源，這些都要保留。
- **THEN** 驗證相同來源重用、不同 Unicode 正規化不得共用、淘汰順序、編譯失敗與取消，並確保 daemon status 不需等執行中腳本。不能弱化來源識別或把使用者資料寫入測量結果。

<!-- @trace
source: idd-688-logging
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/DaemonCommand.swift
  - Sources/SafariBrowser/Daemon/DaemonServer.swift
  - Sources/SafariBrowser/Daemon/LogTail.swift
  - Sources/SafariBrowser/Daemon/PreCompiledScripts.swift
  - Tests/SafariBrowserTests/DaemonWorkTests.swift
  - Sources/SafariBrowser/Daemon/DaemonRouter.swift
  - Sources/SafariBrowser/Utilities/URLText.swift
  - Sources/SafariBrowser/Daemon/DaemonClient.swift
  - Sources/SafariBrowser/Daemon/DaemonLog.swift
-->
