## 1. Page reads and actions

- [x] 1.1 評估讓 wait --for-url 自選較短的檢查間隔，保留 500 ms 預設值 (#674)。以對應測試確認輸出與失敗行為。
- [x] 1.2 建立 CLI 到 Safari 的往返基準，區分程序啟動、AppleScript 與網頁執行成本 (#676)。以對應測試確認輸出與失敗行為。
- [x] 1.3 get text 與 get html 以單次回應區分真正空值和傳輸失敗 (#677)。以對應測試確認輸出與失敗行為。
- [x] 1.4 減少 find 點擊與填寫的 Safari 往返，保留分頁鎖定與動作只執行一次的保證 (#678)。以對應測試確認輸出與失敗行為。
- [x] 1.5 get count 評估把可見性和數量放在同一次頁面讀取 (#709)。以對應測試確認輸出與失敗行為。

## Verification

find click 的正常頁面呼叫由 3 降為 2，fill 由 2 降為 1。空的 get text 與 html 只需一次，保留分段與舊版空白處理。URL 等待可指定 --poll-ms 100 到 500。#709 比對出數字 3.0 與 3 的傳輸差異，依驗收條件保留原路徑。

227 項測試通過。新增離線 FakePage 計數與 CLI、daemon、常駐 MCP 的選用基準。已通過 --transport-test。未啟用需要獨立 Safari 視窗的 --live；未宣稱實機端到端改善。
