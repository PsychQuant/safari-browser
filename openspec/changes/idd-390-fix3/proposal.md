## Why

verify 第 3 輪（#390 comment 7407883214）判定沒有 Blocking、要求 5／5，但留下 17 列範圍內的修正：2 列 MEDIUM（帶旗標時把「判定 `seen`、存下的是 service worker 的回答」寫成無條件；e2e 清理確認不了時整輪照樣通過），其餘是規格與文件的說法、一個沒交叉檢查的回覆、測試強度與 e2e 的副作用。第 2 輪第 12 列也只修了一半：帶旗標而分頁不受控時，三則失敗訊息仍寫 service worker 的條件句。2026-12-04 的決定（comment 7407976111）：17 列全部修，第 12 列剩下的部分也修，之後跑 verify 第 4 輪。

## What Changes

- 程式：頁面腳本把分頁受不受控記在 slot 上；帶旗標、受控而讀取失敗時，照成功的讀取同樣算出判定（不受控的分頁仍不呼叫 `performance`）；Swift 失敗時讀回受控紀錄與判定，訊息寫出判定與它的意思，明確不受控就不寫例外，讀不回紀錄時寫條件句；帶旗標時收到 `fail:service-worker:` 判為損壞的回覆；`bytesNotPDF` 的訊息講這次讀回的內容；`withServiceWorkerPossible` 不再蓋掉 `bytesNotPDF` 依判定的規則。
- 規格：帶旗標、WebKit 沒持有文件時，「寫出的是 fetch 的回答」與「判定通常是 `seen`」分開寫；失敗訊息只在帶旗標且分頁受控（或受控與否讀不到）時寫例外；第 30 行的 scenario 改成沒帶旗標的說法；同源腳本藏起 service worker 時讀取仍交給實際的 controller；封閉狀態格式寫出其餘 code 的 detail；瀏覽器檢查 service worker 更新的請求不算讀取。
- 測試：訊息的標記測試斷言失敗的種類，加不受控與 not-seen 兩列；帶旗標的 `fail:service-worker:` 一列；WebKit 測試的哨兵過濾不依紀錄先後。
- 文件：abstract（MCP 工具描述）、discussion、`TabPDFReader` 檔頭、README、CLAUDE.md、CHANGELOG。
- e2e：profile 核對移回開頭，`-` 跳過 service worker 那一段時以 77 結束；主流程的清理確認不了時算失敗；開頭印出 origin、確認伺服器起來了、清理只比對兩個精確的 scope、檔頭寫明 SIGKILL 的限制。

## Non-Goals

- 不改狀態的封閉格式：受控與否另外從 slot 讀，與 `shownScript` 相同。
- 不改頁面腳本的讀法、判定的算法與旗標的語意。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `save-pdf`: 「save-pdf saves the displayed PDF without a request of its own」、「Only a PDF document is read, and a service worker's part is checked」、「The transfer belongs to one call and one document」三條改寫。
- `non-interference`: 「save-pdf is non-interfering and sends no request of its own」改寫同源腳本那一句，並寫明瀏覽器檢查 service worker 更新的請求不算讀取。

## Impact

- Affected specs: `save-pdf`、`non-interference`
- Affected code:
  - Modified: `Sources/SafariBrowser/Utilities/SavePDFFailure.swift`、`Sources/SafariBrowser/Utilities/TabPDFReader.swift`、`Sources/SafariBrowser/Commands/SavePDFCommand.swift`、`Tests/SafariBrowserTests/TabPDFReaderTests.swift`、`Tests/SafariBrowserTests/TabPDFWebKitTests.swift`、`Tests/e2e-save-pdf.sh`、`README.md`、`CLAUDE.md`、`CHANGELOG.md`
  - New: (none)
  - Removed: (none)
