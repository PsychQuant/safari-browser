## Why

verify 第 2 輪（#390 comment 7405835922）判定沒有 Blocking、要求 5／5，但留下 13 列範圍內的修正：1 列 HIGH（規格把 `fail:service-worker:<detail>` 算成已知 code，`parseStatus` 卻把非空 detail 當成損壞）、2 列 MEDIUM（三支 spec-example 標記測試沒驗存檔；e2e 在真實 profile 用固定埠、清理範圍太廣），其餘是文件精確度、e2e 的小問題與過時註解。2026-12-04 的決定（comment 7406236967）：全部修，之後跑 verify 第 3 輪；MCP 的 `safari.save-pdf` 保留 `allow-service-worker`，文件寫清楚代價。

## What Changes

- 規格：狀態的封閉格式改成「code 已知、detail 是那個 code 該有的形式」，表上加兩列損壞回覆；存下來的是什麼（帶旗標、WebKit 沒持有文件時是 service worker 的回答）；判定是 timing 的觀察值；事前拒絕的依據在頁面自己的 JavaScript 環境；沒帶旗標的讀取失敗時訊息不寫 service worker 的例外；MCP 的 `safari.save-pdf` 有同一個選項。
- 程式：`SavePDFFailure` 的 `notHeld`、`badStatus`、`readFailed`、`bytesNotPDF` 依這次呼叫有沒有帶旗標決定要不要寫那句例外；`TabPDFReader` 丟出這四種錯誤時帶入旗標。
- 文件：`SavePDFCommand` 的 abstract 與 discussion、`PDFCacheFailure` 的提示、README、CLAUDE.md、CHANGELOG。
- 測試：三支 spec-example 標記測試改走存檔路徑；封閉格式的兩列新列；訊息依旗標；MCP 工具清單；改過網址那一格只容許哨兵；過時的註解與欄位。
- e2e：隨機的空閒埠、清理只註銷本次的兩個 scope、`fail` 回傳 0 並改掉 and-fail-or-pass 的寫法、profile 核對移到 service worker 那一段之前並可用 `-` 跳過、`documents` 失敗另外報、改過網址那一格用 `no_new_request`、哨兵之後稍等並改說法。

## Non-Goals

- 不改狀態的封閉格式去帶回分頁受不受控：帶旗標而分頁不受控時，失敗訊息仍寫條件句。
- 不在 MCP 那一側藏起這個選項（2026-12-04 的決定）。
- 不改頁面腳本的讀法與判定。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `save-pdf`: 「save-pdf saves the displayed PDF without a request of its own」、「Only a PDF document is read, and a service worker's part is checked」、「The transfer belongs to one call and one document」三條改寫。
- `non-interference`: 「save-pdf is non-interfering and sends no request of its own」補上事前拒絕的注意事項。

## Impact

- Affected specs: `save-pdf`、`non-interference`
- Affected code:
  - Modified: `Sources/SafariBrowser/Utilities/SavePDFFailure.swift`、`Sources/SafariBrowser/Utilities/TabPDFReader.swift`、`Sources/SafariBrowser/Utilities/PDFCacheFailure.swift`、`Sources/SafariBrowser/Commands/SavePDFCommand.swift`、`Tests/SafariBrowserTests/TabPDFReaderTests.swift`、`Tests/SafariBrowserTests/TabPDFWebKitTests.swift`、`Tests/SafariBrowserTests/MCPToolCatalogTests.swift`、`Tests/e2e-save-pdf.sh`、`README.md`、`CLAUDE.md`、`CHANGELOG.md`
  - New: (none)
  - Removed: (none)
