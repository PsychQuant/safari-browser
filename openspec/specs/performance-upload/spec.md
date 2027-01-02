# performance-upload Specification

## Purpose

Bounded file upload with bounded work and stable command behavior.

## Requirements

### Requirement: Bounded file upload

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Keep byte order, file limits, slot isolation and single delivery of input and change. Reduce encoding work and independent address probes.

#### Scenario: upload --js 用 UTF-8 位移切割 Base64，避免逐字素走訪整份檔案 (#681)

- **WHEN** UploadCommand.uploadViaJSDataTransfer 與 UploadFrame.upload 都用 String.index(offsetBy:) 每 200,000 字元取一段。前者還以 String.count 求總段數。Base64 是 ASCII。
- **THEN** 兩路徑共用限 Base64 的切段方式，進度用 utf8.count。逐段比對 0、1、剛好整段、跨段、含填補字元與上限資料。保留大小限制、檔案內容、索引、每十段導頁檢查、目標與清理。不可把一般 Unicode 字串改成相同切法。

#### Scenario: upload --js 評估用 Uint8Array.fromBase64 直接產生檔案位元組 (#682)

- **WHEN** UploadCommand.swift 及 UploadFrame.giveScript 目前先 atob 產生二進位字串，再以 charCodeAt 逐個寫入 Uint8Array。非持久性 WKWebView 的 10 MiB 合成資料，交錯九批中位數為 34 ms，原生 Uint8Array.fromBase64 約 1 ms。逐位元組相符。僅量解碼，未含 Safari 傳輸。
- **THEN** 維持檔案長度、MIME、檔名、內容與 input/change 順序，不得重送事件或誤填其他文件。用現有 WebKit 測試及端到端量測確認。

#### Scenario: upload --js 把導頁檢查合併進起始與分段回應，減少額外 Safari 往返 (#683)

- **WHEN** 一般頁面的 UploadCommand.uploadViaJSDataTransfer 先獨立讀網址，再建立 buffer，每滿十段再獨立讀一次。10 MiB 檔案對應 70 段，額外網址讀取共 8 次。iframe 的文件與欄位綁定走另一條路徑。
- **THEN** 以 0、9、10、11、70 段驗證呼叫數，實測 p50、p95 與檔案內容。與 #14、#454 的防護一起測。

<!-- @trace
source: idd-681-upload
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Utilities/UploadFrame.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/Utilities/UploadChunks.swift
  - Tests/SafariBrowserTests/UploadBufferIsolationTests.swift
-->
