## 1. 程式與測試（已在 branch 上，verify 第 2 輪通過）

- [x] 1.1 `ChunkedReadProfileTargetTests`：`--window N`、只有 `--profile`、`--window N --tab-in-window M`、非目前分頁、沒有視窗 id 的記錄、沒有 profile，六個測試檢查每一趟打到同一個分頁。
- [x] 1.2 `SafariBridge.doJavaScriptLarge`：有 profile 而目標是位置式時在進入點解析一次；存放不再另外傳 profile。

## 2. 文件（verify 的 F2）

- [x] 2.1 `CHANGELOG.md`：「a miss during such a read now names `window id W`」補上沒有視窗 id 的記錄不適用。
- [x] 2.2 `CLAUDE.md`：同一句補上同樣的子句。

## 3. 規格

- [x] 3.1 `document-targeting`：新增 requirement 與四個 scenario；改寫例外清單的那一句。`spectra validate` 通過。
