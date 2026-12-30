## Why

verify 第 4 輪（#390 comment 7416896996）判 FAIL：1 列 Blocking（帶旗標、受控而超過大小上限的失敗沒有寫出判定）與 17 列範圍內修正，其中 4 列 MEDIUM：`bytesNotPDF` 的開頭對每一次讀取都改了，下游依開頭分類的 skill 會把它分到「整批暫停」；訊息的標記測試是同義反覆；新訊息把 timing 的觀察寫成確定；e2e 清理分不出註冊是不是這一輪的。照前幾輪的決定全部修，原則是收窄、不新增開頭。

## What Changes

- 程式：`tooLarge` 帶判定；訊息的開頭照 v2.9.0，只有判定是 `seen`、`unconfirmed`（或紀錄讀不回來）時 `bytesNotPDF` 才說「What the read returned」；說明句改成「這個網址的 timing 項目顯示……」；只在會用到判定的失敗才讀回受控紀錄，取消照樣丟出。
- 規格：訊息的定義、開頭的規則、`tooLarge`、受控紀錄也來自頁面；Example 表照新的訊息。
- 測試：標記測試每一列檢查必要與禁止的片語；開頭維持原字樣；受控紀錄的解析；用不到時不讀紀錄；哨兵過濾的測試移到不跳過的類別。
- e2e：開視窗之前核對前景 profile；註冊前發現同 scope 的舊註冊就不跑；伺服器檢查重試；開過視窗之後才收養；埠要是數字。
- 文件：CLAUDE.md 的舊名、pdf-cache 提示、README、CHANGELOG。

## Non-Goals

- 不新增任何錯誤訊息的開頭，也不改既有開頭（`bytesNotPDF` 那一個條件式的例外除外）。
- 不改判定的算法與狀態的封閉格式。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `save-pdf`: 「save-pdf saves the displayed PDF without a request of its own」、「Only a PDF document is read, and a service worker's part is checked」兩條改寫。

## Impact

- Affected specs: `save-pdf`
- Affected code:
  - Modified: `Sources/SafariBrowser/Utilities/SavePDFFailure.swift`、`Sources/SafariBrowser/Utilities/TabPDFReader.swift`、`Sources/SafariBrowser/Utilities/PDFCacheFailure.swift`、`Tests/SafariBrowserTests/TabPDFReaderTests.swift`、`Tests/SafariBrowserTests/TabPDFWebKitTests.swift`、`Tests/e2e-save-pdf.sh`、`README.md`、`CLAUDE.md`、`CHANGELOG.md`
  - New: (none)
  - Removed: (none)
