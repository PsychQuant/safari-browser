## 1. 測試先行（RED）

- [x] 1.1 `TabPDFReaderTests` 的 `spec-example: save-pdf / the exception in the error messages`：`unconfirmed` 列加必要片語 `shows whether` 與禁止片語 `service worker handled the read`、`did not handle the read`；Example 寫「opens」的格子以 `^` 標示、用 `hasPrefix` 檢查；新增「判定 seen、以 `%PDF-` 開頭卻讀不了」一列；`SavePDFFailureTests` 的 `unconfirmed` 加 `shows whether`（第 5 輪第 1、2、5 列；requirement「save-pdf saves the displayed PDF without a request of its own」）。驗證：實作前編譯不過（`SavePDFFailure.unreadablePDF` 不存在）。

## 2. 實作（GREEN）

- [x] 2.1 `SavePDFFailure.unreadablePDF(detail:serviceWorker:)`：訊息是 pdf-cache 那則逐字加判定；`TabPDFReader.publish` 只在判定不是 `none` 時轉換（第 5 輪第 2 列；requirement「save-pdf saves the displayed PDF without a request of its own」）。驗證：1.1 綠燈；mutant「unconfirmed 那句寫成經手了」與「不轉換」各自讓 1.1 紅燈。

## 3. 文件

- [x] 3.1 `SavePDFFailure` 的說明、CLAUDE.md（規則指向 `TabPDFReader.awaitCompletion`、unreadable、e2e 行為）、e2e 檔頭、README、CHANGELOG（第 5 輪第 3、6、8、10、13 列）。驗證：`bash -n Tests/e2e-save-pdf.sh`，內容審查。

## 4. 驗證

- [x] 4.1 `make test`、`make test-save-pdf-webkit` 全綠。
