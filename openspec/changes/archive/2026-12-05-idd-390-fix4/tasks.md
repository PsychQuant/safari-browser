## 1. 測試先行（RED）

- [x] 1.1 `TabPDFReaderTests` 的 `spec-example: save-pdf / the exception in the error messages` 每一列放必要與禁止的片語並直接檢查實際訊息，加「超過大小上限、判定 seen」一列（第 4 輪第 1、3 列；requirement「save-pdf saves the displayed PDF without a request of its own」）。驗證：實作前編譯不過（`tooLarge` 沒有判定）。
- [x] 1.2 `SavePDFFailureTests`：五種失敗在每一種判定下的說明句（只講 timing 項目顯示什麼）、開頭維持 v2.9.0 的字樣、受控紀錄的嚴格解析；`SavePDFCommandTests`：用不到判定的失敗不讀紀錄（第 4 輪第 2、4、11、15 列；requirement「save-pdf saves the displayed PDF without a request of its own」與「Only a PDF document is read, and a service worker's part is checked」）。驗證：實作前紅燈。
- [x] 1.3 哨兵過濾的測試移到不跳過的 `TabPDFSentinelFilterTests`（第 9 列；requirement「Only a PDF document is read, and a service worker's part is checked」）。驗證：`make test` 會跑它。

## 2. 實作（GREEN）

- [x] 2.1 `SavePDFFailure`：`tooLarge` 帶 `ServiceWorkerPart`；`serviceWorkerSentence` 與 `serviceWorkerClause` 只講 timing 項目顯示什麼；`bytesNotPDF` 的開頭依判定（第 1、2、4、6 列）。驗證：1.1、1.2 綠燈。
- [x] 2.2 `TabPDFReader`：只在 `withServiceWorker` 會用到時讀回受控紀錄，取消照樣丟出；註解跟上行為（第 10、11、18 列；requirement「Only a PDF document is read, and a service worker's part is checked」）。驗證：1.2 綠燈。

## 3. e2e 與文件

- [x] 3.1 `Tests/e2e-save-pdf.sh`：開視窗之前核對前景 profile；註冊前查同 scope 的舊註冊；伺服器檢查重試；開過視窗之後才收養；埠要是數字（第 5、8、12、13、17 列；requirement「save-pdf saves the displayed PDF without a request of its own」）。驗證：`bash -n`，沒有 `E2E_SAVE_PDF_OK=1` 時以 77 結束，清理頁的 JavaScript 以 `node --check` 檢查。
- [x] 3.2 CLAUDE.md 的舊名與新規則、pdf-cache 提示、README、CHANGELOG（第 7、14、16 列）。驗證：`grep serviceWorkerPossible` 在 CLAUDE.md、Sources、Tests 都沒有。

## 4. 驗證

- [x] 4.1 `make test`、`make test-save-pdf-webkit` 全綠；mutant：`tooLarge` 不帶判定、說明句拿掉「timing entries」，各自讓 1.1 或 1.2 紅燈，再改回來。
