# performance-snapshot Specification

## Purpose

Snapshot and page log rendering with bounded work and stable command behavior.

## Requirements

### Requirement: Snapshot and page log rendering

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Keep references, Unicode, masking and control escapes intact. Reuse the original oversized snapshot and allow selecting recent messages before rendering.

#### Scenario: snapshot 只讀一次候選標籤文字，並直接擷取前三個 CSS 類別 (#673)

- **WHEN** v3.0.0 的互動快照會反覆取得 textContent 與 trim，並複製完整 classList 後才取前三個。可在 placeholder 和 aria-label 都未命中時才讀一次文字，並使用有上限的 slice。
- **THEN** 驗收須保留標籤優先序、長度判斷、空白折疊、前三個類別、密碼遮蔽、SVG 連結與 @ref 順序。比對少量及大量類別。

#### Scenario: snapshot 在支援的 WebKit 使用原生 toWellFormed 處理不完整代理對 (#675)

- **WHEN** wholeCharactersJS 在 JSON.stringify 時對每個字串套用正規表示式。可優先使用原生 toWellFormed，功能不可用時沿用原處理。維持 #666 的修復及原本的 U+FFFD 行為。
- **THEN** 驗收需比對正常 Unicode、配對及孤立碼元、截斷、整頁與互動輸出，以及無此方法的執行環境。

#### Scenario: 超出單次傳輸容量的 snapshot 直接保留第一次掃描結果，避免整頁重掃 (#694)

- **WHEN** SnapshotCommand.snapshotReply 先執行整份掃描，空白或 JSON 無法解析時再以 doJavaScriptLarge 執行相同腳本。#615 已減少傳輸量，超過容量時仍會重做 DOM 走訪、樣式判斷與 __sbRefs。動態頁面兩次掃描也可能不同。
- **THEN** 以 FakePage 限制回應容量並計算 querySelectorAll、樣式讀取和掃描次數。觸發分段時應只走訪一次，正常小頁不多一趟。驗證截斷、密碼、Unicode、隱藏內容、分頁切換、並行與清理，避免把錯誤當成功。量測端到端與峰值記憶體。

#### Scenario: TerminalText.visible 對不需要跳脫的文字直接保留原字串 (#697)

- **WHEN** v3.0.0 的快照、頁面訊息與錯誤使用 visible，即使完全不需要跳脫也會逐個純量重建整串。#635 改的是另一個 escaped 函式。
- **THEN** 建議只針對確認不需轉換的情境提早回傳，或找到首個需要跳脫的純量後繼續原有逐字處理。比較完整控制字元集合、雙向文字、組合字元、keeping 例外和大量密集跳脫；輸出必須逐位元組相同。不可放寬 #664 的單行規則。

#### Scenario: console 和 errors 支援只取最近 N 則訊息，避免整份緩衝區轉字串回傳 (#710)

- **WHEN** PageLog.script 目前會對整個緩衝區逐則轉換、縮排和 join，之後才傳回。長時間除錯若只需要剛發生的訊息，仍得重做全部處理，大回應還可能再讀長度或分段。
- **THEN** 以 0、少量、10,000 則訊息測試，涵蓋多行、控制字元、Unicode、單則超長與新增訊息。保留 #667 的縮排與終端保護。比對完整讀取最後 N 則的內容及順序、跨橋大小、時間與呼叫數。

<!-- @trace
source: idd-673-snapshot
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/Utilities/TerminalText.swift
  - Tests/SafariBrowserTests/SnapshotLineTests.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Tests/SafariBrowserTests/SnapshotTransferTests.swift
  - Sources/SafariBrowser/Utilities/PageLog.swift
  - Sources/SafariBrowser/Commands/ErrorsCommand.swift
-->
