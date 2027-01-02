# performance-pdf-files Specification

## Purpose

Verified PDF publication with bounded work and stable command behavior.

## Requirements

### Requirement: Verified PDF publication

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Read each record header once and publish memory-backed PDF data through the restricted destination stage with all existing checks.

#### Scenario: pdf-cache 讀取 WebKit 紀錄時只解析一次共用檔頭 (#696)

- **WHEN** WebKitCacheReader.readEntry 已持有同一份 head。parseRecordKey 與 parseRecordBody 各自用 Array(data) 建立 Cursor，後者再讀一次版本、三個字串、範圍與識別欄位。正常完整記錄重複配置和解碼。
- **THEN** 以合成 v17/v18 資料、截斷、部分範圍及大批紀錄比較解析次數、輸出、錯誤、記憶體與總時間。

#### Scenario: save-pdf 從記憶體寫入驗證用暫存檔，減少一份完整 PDF 的落地與回讀 (#712)

- **WHEN** TabPDFReader.publish 已有 read.bytes，先經 stage 寫入私有資料夾，再由 PDFCacheOutput.copyVerified 讀回並寫入目的資料夾的暫存檔，驗證後才發布。這與 #686 的 Base64 傳輸不同，發生於取得所有位元組之後。
- **THEN** 對 1、10、50 MiB 合成 PDF 量測寫入量、暫存空間峰值及耗時，確認輸出逐位元組相同。測試無效資料、磁碟不足、並行目的檔變動與權限失敗。

<!-- @trace
source: idd-696-pdf-files
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Utilities/PDFCacheOutput.swift
  - Tests/SafariBrowserTests/TabPDFReaderTests.swift
  - Tests/SafariBrowserTests/TabPDFWebKitTests.swift
  - Sources/SafariBrowser/Utilities/TabPDFReader.swift
  - Sources/SafariBrowser/Utilities/WebKitCacheReader.swift
-->
