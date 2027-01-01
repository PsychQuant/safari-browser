## 1. Local fixed-duration waits

- [x] 1.1 Reproduce the old behavior with LocalTimedWaitTests and confirm the regression assertions fail.
- [x] 1.2 只處理無目標、單一合法毫秒引數的本機 wait，沿用既有時間換算、取消與輸出行為。啟用程序追蹤時保留子程序，避免破壞追蹤契約。帶其他旗標、無效引數、網址、JS 或抖動等待仍走原路徑。以實際執行檔比對結果及時間。 Verify with LocalTimedWaitTests and the related command tests.
