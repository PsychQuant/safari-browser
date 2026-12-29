## 1. 測試先行（RED）

- [x] 1.1 `Tests/SafariBrowserTests/TabPDFReaderTests.swift` 的 `spec-example: save-pdf / the closed status format` 加兩列：`fail:service-worker:x` 與 `fail:status:abc` 都是損壞的回覆。程式本來就這樣判，這兩列釘住規格新寫明的行為（verify 第 2 輪第 1 列；requirement「The transfer belongs to one call and one document」）。驗證：這支測試綠燈。
- [x] 1.2 同一檔新增 `spec-example: save-pdf / the exception in the error messages`：表中四列逐一經 `TabPDFReader.read`（替身頁面）丟出失敗，斷言沒帶旗標時訊息說沒有送出請求、不含「service worker」，帶旗標時含那句例外（第 12 列；requirement「save-pdf saves the displayed PDF without a request of its own」）。驗證：實作前紅燈，失敗在訊息斷言。
- [x] 1.3 MCP 工具清單測試新增 `spec-example: save-pdf / the MCP option`：由指令的參數產生的清單裡，`safari.save-pdf` 有布林選項 `allow-service-worker`，說明含「the service worker can then see the read」（第 8 列；requirement「Only a PDF document is read, and a service worker's part is checked」）。驗證：這支測試綠燈（行為已在），拿掉 flag 的說明那句時會紅。
- [x] 1.4 三支 spec-example 標記測試改走存檔路徑並比對檔案：`an uncontrolled tab never reads resource timing` 與 `an entry above 0 outweighs one without a number` 經 `SavePDFCommand`（替身頁面）執行，斷言寫出的檔案與輸出行的判定；`TabPDFWebKitTests` 的 `a no-store PDF in a tab no service worker controls` 改用 `save()` 並比對檔案，保留請求紀錄與網址參數的斷言（第 2 列）。驗證：三支綠燈，且各自讀到了寫出的檔案。
- [x] 1.5 `TabPDFWebKitTests` 改過網址那一格（answered）沒帶旗標的檢查改成期間只有哨兵的紀錄（第 10 列）；`TabPDFReaderTests` 第 200 行附近的過時註解、每列都是 true 的 allow 欄、拒絕路徑不讀的 workerStart 變化拿掉或改寫（第 11 列）。驗證：這些測試綠燈。

## 2. 實作（GREEN）

- [x] 2.1 `SavePDFFailure`：`notHeld`、`badStatus`、`readFailed`、`bytesNotPDF` 帶一個「這次呼叫有沒有帶旗標」的值（預設沒有），訊息依它決定要不要寫那句例外；`TabPDFReader` 在 `awaitCompletion` 與 `read` 丟出這四種錯誤時帶入旗標。驗證：1.2 綠燈，既有的訊息測試照新寫法更新後綠燈。
- [x] 2.2 `SavePDFCommand` 的 abstract（也是 MCP 工具描述）與 discussion、檔頭註解，`PDFCacheFailure` 給 pdf-cache 的提示：存下來的是什麼（帶旗標、WebKit 沒持有文件時是 service worker 的回答）、事前拒絕的依據在頁面自己的 JavaScript（第 4、5 列；requirement「Only a PDF document is read, and a service worker's part is checked」與「save-pdf is non-interfering and sends no request of its own」）。驗證：`.build/debug/safari-browser save-pdf --help` 的文字、`PDFCacheNamesSavePDFTests` 綠燈。
- [x] 2.3 `TabPDFWebKitTests` 的哨兵：回報與請求都進了紀錄之後再等一下，註解改成「很可能」而不是保證（第 9 列）。驗證：`PATH=/usr/bin:$PATH make test-save-pdf-webkit` 全綠。

## 3. e2e

- [x] 3.1 `Tests/e2e-save-pdf.sh`：沒有指定 `E2E_SAVE_PDF_PORT` 時用隨機的空閒埠；清理頁只註銷 scope 是 `/sw-pass/` 或 `/sw-net/` 的註冊（第 3 列）；`pass` 與 `fail` 一律回傳 0，改過網址那一格的 and-fail-or-pass 改成 if/else 並用 `no_new_request`（第 6、10 列）；profile 核對移到 service worker 那一段之前，`E2E_SAVE_PDF_PROFILE=-` 跳過那一段，`documents` 失敗另外報；檔頭註解照新行為（第 7 列）；哨兵之後稍等，說法改成「很可能」（第 9 列）。驗證：`bash -n`、不設 `E2E_SAVE_PDF_OK` 時結束碼 77；Safari 上的一次完整執行在程式定案後由 Claude 在維護者準備好視窗後跑。

## 4. 文件

- [x] 4.1 `README.md` 的 save-pdf 一節、`CLAUDE.md`〈Tab PDFs〉、`CHANGELOG.md`：存下來的是什麼、判定是觀察值、事前拒絕的依據、MCP 保留這個選項與它的代價（不再寫「等維護者決定」）、哨兵的說法（第 4、5、8、9 列）。驗證：`grep` 找不到「still to be decided」與「等維護者決定」這兩種說法。
