## Why

verify 第 5 輪（#390 comment 7417899359，預告的停損輪）剩 2 列 MEDIUM：訊息的標記測試沒有檢查 `unconfirmed` 那一格的意思；帶旗標、受控而讀回的位元組以 `%PDF-` 開頭卻讀不了時，判定已知卻沒寫。維護者 2026-12-05 決定（comment 7426682642）只修這 2 列與幾列只動文件、規格、測試片語的 LOW，不再跑完整 verify，直接跑 Safari e2e、開 PR。

## What Changes

- 程式：帶旗標、受控（判定不是 `none`）而位元組以 `%PDF-` 開頭卻讀不了時，丟出 `SavePDFFailure.unreadablePDF`，訊息逐字照用 pdf-cache 的那一則，後面加判定的說明句；其他情形照舊丟 pdf-cache 的錯誤。
- 測試：標記測試的 `unconfirmed` 列加必要片語 `shows whether` 與禁止片語；Example 寫「opens」的格子以開頭檢查；新增 unreadable 一列。
- 規格：unreadable 的失敗寫出判定；讀完本文之後的失敗沿用那時的判定；紀錄讀不回來時 `bytesNotPDF` 的開頭；Example 表加一列。
- 文件：CLAUDE.md 的指向與 e2e 行為、`SavePDFFailure` 的說明、e2e 檔頭、README、CHANGELOG。

## Non-Goals

- 不跑第 6 輪完整 verify（2026-12-05 的決定）。
- 不改 pdf-cache 錯誤的訊息與開頭，也不改沒帶旗標時丟出的錯誤。
- 第 5 輪其餘的 LOW／INFO（e2e 的收養與查詢邊界、讀回紀錄的期限與取消測試、`no:<x>` 的解析）列在 PR 內文，不在這一輪修。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `save-pdf`: 「save-pdf saves the displayed PDF without a request of its own」改寫。

## Impact

- Affected specs: `save-pdf`
- Affected code:
  - Modified: `Sources/SafariBrowser/Utilities/SavePDFFailure.swift`、`Sources/SafariBrowser/Utilities/TabPDFReader.swift`、`Tests/SafariBrowserTests/TabPDFReaderTests.swift`、`Tests/e2e-save-pdf.sh`、`README.md`、`CLAUDE.md`、`CHANGELOG.md`
  - New: (none)
  - Removed: (none)
