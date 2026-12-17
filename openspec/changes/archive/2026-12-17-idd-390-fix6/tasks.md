## 1. 測試先行（RED）

- [x] 1.1 `SavePDFFailureTests`：`testTheControlRecordIsReadStrictly` 把 `no:`、`no:seen`、`no:unconfirmed`、`no:x` 列為 `unknown`（第 14 列）；新增 `testARefusedReadSpeaksOfNoAnswer`（第 7 列）；Example 測試的兩列 `notHeld` 禁止「answer」（requirement「save-pdf saves the displayed PDF without a request of its own」）。新增 `TabPDFRecordReadTests` 三支：過了期限不讀紀錄、讀紀錄時被取消照樣是取消、讀回之後才被取消也不會丟掉（第 9 列）。驗證：實作前這些測試失敗（12 處）。

## 2. 實作（GREEN）

- [x] 2.1 `SavePDFFailure.serviceWorkerSentence`／`serviceWorkerClause` 加 `answered`，`notHeld` 用 `false`；`TabPDFReader.serviceWorkerPart` 只認 `no:none`；`awaitCompletion` 只在期限內讀紀錄並在讀回後檢查取消；說明跟上（第 7、9、14、16 列）。驗證：1.1 綠燈；四個 mutant 各自讓對應測試紅燈。

## 3. e2e 腳本

- [x] 3.1 `Tests/e2e-save-pdf.sh`：記下已開的視窗、只收養新開的；`open` 失敗與查詢失敗就停；查舊註冊的頁面沒回答照實報告；埠號先決定再建暫存目錄、選埠失敗的訊息；`check_workers` 改設變數（第 4、11、15 列）。驗證：`bash -n`；新的 AppleScript 以 `osacompile` 編譯；視窗 id 清單的格式以一次唯讀查詢核對。沒有在 Safari 上跑。

## 4. 文件與驗證

- [x] 4.1 CHANGELOG、CLAUDE.md、規格；`make test`、`make test-save-pdf-webkit` 全綠。
