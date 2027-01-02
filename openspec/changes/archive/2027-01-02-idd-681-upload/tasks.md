## 1. Bounded file upload

- [x] 1.1 upload --js 用 UTF-8 位移切割 Base64，避免逐字素走訪整份檔案 (#681)。以對應測試確認輸出與失敗行為。
- [x] 1.2 upload --js 評估用 Uint8Array.fromBase64 直接產生檔案位元組 (#682)。以對應測試確認輸出與失敗行為。
- [x] 1.3 upload --js 把導頁檢查合併進起始與分段回應，減少額外 Safari 往返 (#683)。以對應測試確認輸出與失敗行為。

## Verification

兩條 JS 上傳路徑以 UTF-8 索引切割 Base64，優先用欄位所屬環境的 Uint8Array.fromBase64，舊引擎保留 atob。一般路徑把網址檢查合併到起始及每十段的回應，交付前再檢查是否換頁。

98 項測試通過，包括 2 項啟用 UPLOAD_WEBKIT 的真實 WebKit 測試。涵蓋 0、1、9、10、11、70 段、填補、同頁交錯、失敗清理、iframe 與網址遮蔽。300,000 bytes 的兩段案例從 5 次腳本降至 4 次。
