## 1. One syntax probe per large request

- [x] 1.1 Characterize the old output with ResultSlotCommandTests and establish a performance baseline.
- [x] 1.2 同一命令只計算一次提示，將結果交給內層使用，讓執行證據與選擇包裝的依據一致。維持跨請求隔離、過長輸入、語法錯誤、導頁與不得重播的規則。 Verify with ResultSlotCommandTests and the related command tests.
