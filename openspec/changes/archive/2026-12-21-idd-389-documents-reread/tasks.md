## 1. 測試先行（RED）

- [x] 1.1 `DocumentsRereadTests`：`FlakyListing` 改成逐次指定失敗種類；新增 `testFailuresOfTwoKindsAreCountedByKind`（三種混合順序），在改程式之前因訊息仍寫「on each of 3 reads」而失敗。
- [x] 1.2 新增 `testTheLastReadDecidesTheErrorAndAGoodReadEndsTheReads`：最後一次是「一個視窗被讀到兩次」時丟解碼器的錯誤；兩種失敗之後讀成功就回傳清單。

## 2. 實作（GREEN）

- [x] 2.1 `SafariBridge.listAllWindowsRereadingOnChange`：數 Safari 回 -1719／-1728 的次數，訊息寫「on each of 3 reads」或「on N of 3 reads …, the last read included, and one window was read twice on the rest」。
- [x] 2.2 docstring 與 CHANGELOG 的兩句（F7）。

## 3. 規格

- [x] 3.1 `document-listing` 新增 requirement 與六個 scenario。
- [x] 3.2 `window-enumeration`「The enumeration decoder fails closed」改寫一句。`spectra validate` 通過。
