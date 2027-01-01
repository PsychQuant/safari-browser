## 1. Efficient local record validation

- [x] 1.1 Characterize the old output with LocalValidationTests and establish a performance baseline.
- [x] 1.2 找到第一個非空白純量就停止，回傳未修改的原文。日期只在能確定屬於可輸出年份的範圍內使用快速判斷，年界、無效數值與特殊時區保留原判定。逐筆比對與量測後採用。 Verify with LocalValidationTests and the related command tests.
