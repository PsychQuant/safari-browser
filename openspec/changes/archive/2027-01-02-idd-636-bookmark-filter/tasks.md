## 1. Avoid redundant bookmark filtering

- [x] 1.1 Characterize the old output with BookmarkFilteringTests and establish a performance baseline.
- [x] 1.2 無條件直接回傳原有資料，先排除資料夾不符的書籤，再檢查標題和網址。核對空字串、大小寫、Unicode、順序與重複項目並量測。 Verify with BookmarkFilteringTests and the related command tests.
