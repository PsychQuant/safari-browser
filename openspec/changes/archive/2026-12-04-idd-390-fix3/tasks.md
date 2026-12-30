## 1. 測試先行（RED）

- [x] 1.1 `Tests/SafariBrowserTests/TabPDFReaderTests.swift` 的 `spec-example: save-pdf / the exception in the error messages` 照新的 Example 表逐列執行，斷言丟出的失敗種類與 `serviceWorkerPossible`，不只比對訊息裡有沒有「service worker」：加「帶旗標、不受控、WebKit 沒持有」→ 不寫例外，「帶旗標、讀不回受控紀錄」→ 寫，「帶旗標、判定 not-seen、不是 PDF」→ 寫（第 3 輪第 6、8 列；requirement「save-pdf saves the displayed PDF without a request of its own」）。驗證：實作前「不受控、WebKit 沒持有」那一列紅燈。
- [x] 1.2 同一檔的 `spec-example: save-pdf / a verdict the call could not produce` 改成表的兩列：沒帶旗標的 `ok:3:4:not-seen` 與帶旗標的 `fail:service-worker:` 都是損壞的回覆（第 9 列；requirement「Only a PDF document is read, and a service worker's part is checked」）。驗證：實作前帶旗標那一列紅燈。
- [x] 1.3 `SavePDFFailureTests`：`bytesNotPDF` 的訊息講這次讀回的內容、不說「What the tab holds」；`withServiceWorkerPossible` 對 `bytesNotPDF(serviceWorkerPossible: false)` 原樣回傳（第 1、16 列；requirement「save-pdf saves the displayed PDF without a request of its own」）。驗證：實作前紅燈。
- [x] 1.4 `Tests/SafariBrowserTests/TabPDFWebKitTests.swift` 的哨兵過濾 `onlySentinel` 不依紀錄先後：加一支測試，`GET /sw/sw.js` 排在哨兵之前也算只有哨兵，多出一筆文件的請求就不算（第 14 列；requirement「Only a PDF document is read, and a service worker's part is checked」與「save-pdf is non-interfering and sends no request of its own」）。驗證：實作前紅燈。
- [x] 1.5 `Tests/SafariBrowserTests/MCPToolCatalogTests.swift` 的 MCP 選項測試加一個斷言：工具描述寫出受控的判斷在頁面自己的 JavaScript（第 4 列；requirement「Only a PDF document is read, and a service worker's part is checked」）。驗證：實作前紅燈。
- [x] 1.6 `TabPDFReaderTests` 的 `spec-example: save-pdf / the closed status format` 照規格新寫明的 detail 形式加兩列：`fail:not-held:AbortError` 讀成 WebKit 沒持有、detail 照原文，`fail:read-failed:` 讀成讀取失敗（第 15 列；requirement「The transfer belongs to one call and one document」）。驗證：這兩列綠燈（行為已在），釘住規格的說法。

## 2. 實作（GREEN）

- [x] 2.1 `TabPDFReader.startScript` 判斷受不受控之後把結果記在 slot（`s.ctl`），`awaitCompletion` 在帶旗標而讀取失敗時另外讀它：明確不受控就不寫例外，受控或讀不到就寫；帶旗標而收到 `fail:service-worker:` 時判為損壞的回覆。封閉狀態格式不動（第 6、9 列；requirement「save-pdf saves the displayed PDF without a request of its own」與「Only a PDF document is read, and a service worker's part is checked」）。驗證：1.1、1.2 綠燈，既有的腳本測試（不含別的網路 API、不宣告全域）綠燈。
- [x] 2.2 `SavePDFFailure`：`bytesNotPDF` 的訊息改講這次讀回的內容；`withServiceWorkerPossible` 對 `bytesNotPDF` 原樣回傳（第 1、16 列）。驗證：1.3 綠燈。
- [x] 2.3 `SavePDFCommand` 的 abstract（也是 MCP 工具描述）加一句受控的判斷在頁面裡；discussion 與 `TabPDFReader` 檔頭把「寫出的是 fetch 的回答」與「判定通常是 seen」分開寫（第 1、4 列；requirement「Only a PDF document is read, and a service worker's part is checked」）。驗證：1.5 綠燈，`.build/debug/safari-browser save-pdf --help` 的文字。
- [x] 2.4 `TabPDFWebKitTests` 的 `onlySentinel` 改成在哪裡都容許瀏覽器檢查 service worker 更新的請求（第 14 列）。驗證：1.4 綠燈，`PATH=/usr/bin:$PATH make test-save-pdf-webkit` 全綠。

## 3. 文件

- [x] 3.1 `README.md` 的 save-pdf 一節、`CLAUDE.md`〈Tab PDFs〉、`CHANGELOG.md`：帶旗標時寫出的是 fetch 的回答、判定通常是 seen；失敗訊息只在分頁受控（或讀不到）時寫例外；同源腳本藏起 service worker 時讀取仍交給它；事前拒絕的依據；e2e 的 profile 與跳過（第 1、4、5、7、10、11 列；requirement「save-pdf is non-interfering and sends no request of its own」）。驗證：內容審查，CLAUDE.md 有第 4、5 列的三點。

## 4. e2e

- [x] 4.1 `Tests/e2e-save-pdf.sh`：開頭印出 origin，確認伺服器行程還在而且連得上才繼續；profile 核對移到 fixture 視窗開好之後、任何案例之前，不符就整輪停，`-` 才在前景 profile 跑並跳過 service worker 那一段，跳過時以 77 結束、摘要寫出跳過；主流程的清理確認不了時算失敗；清理頁只比對兩個精確的 scope；檔頭寫明 SIGKILL 會留下註冊與清法（第 2、10、11、12、13 列；requirement「save-pdf saves the displayed PDF without a request of its own」）。驗證：`bash -n Tests/e2e-save-pdf.sh`，沒有 `E2E_SAVE_PDF_OK=1` 時照舊以 77 結束；Safari 上的實跑在 verify 第 4 輪之後。

## 5. 驗證

- [x] 5.1 `PATH=/usr/bin:$PATH make test` 與 `PATH=/usr/bin:$PATH make test-save-pdf-webkit` 全綠；mutant：拿掉讀 `s.ctl`（一律當成受控）、拿掉帶旗標的交叉檢查，各自讓 1.1、1.2 紅燈，再改回來。驗證：結果寫進 Implementation Complete，連同第 17 列（封存的 fix2 `tasks.md` 1.2 的說法）的註明。

## 6. 失敗時的判定（spectra-verify warning 2）

- [x] 6.1 `TabPDFReaderTests` 的 `spec-example: save-pdf / the exception in the error messages` 照新的表：帶旗標、受控而讀取失敗時斷言失敗帶著判定（沒有 timing 紀錄是 `unconfirmed`、有 `workerStart` 大於 0 的是 `seen`，404 也一樣），訊息與預期逐字相同；不受控與沒帶旗標的列斷言頁面沒有呼叫 `performance`；`SavePDFFailureTests` 斷言四種失敗在每一種判定下的說法（requirement「save-pdf saves the displayed PDF without a request of its own」）。`TabPDFWebKitTests` 的 never-loaded 改成期待 `seen`。驗證：實作前編譯不過。
- [x] 6.2 `SavePDFFailure.ServiceWorkerPart`（`none`／`unknown`／`verdict`）取代布林；頁面腳本的 `fail()` 在帶旗標、受控而失敗時照成功的讀取算出判定；`TabPDFReader` 失敗時讀回 `<ctl>:<verdict>`（requirement「save-pdf saves the displayed PDF without a request of its own」與「The transfer belongs to one call and one document」）。驗證：6.1 綠燈，WebKit 19/19；mutant「失敗時不算判定」讓 6.1 紅燈。
- [x] 6.3 文件：README 的失敗說明寫出判定、指回同源腳本的例外，`So it saves what the tab holds` 加上限定，save-pdf 一節提到 `E2E_SAVE_PDF_PROFILE`；CHANGELOG 的 `(verdict seen)` 改成 usually；CLAUDE.md 的四則失敗那一句（spectra-verify warning 3、suggestion 1、2；requirement「save-pdf is non-interfering and sends no request of its own」）。驗證：內容審查。
