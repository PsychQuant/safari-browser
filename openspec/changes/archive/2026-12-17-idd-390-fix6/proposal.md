## Why

PR #435 合併前，維護者決定先修第 5 輪 verify（#390 comment 7417899359）還沒處理的 7 列 LOW／INFO（2026-12-17，comment 7799590731：「要合併要修」）。其中第 4、11 列會讓 e2e 在出錯時下錯的結論；第 11 列在合併 main 之後的第 2 次 e2e 就碰到了。

## What Changes

- 第 7 列：讀取被 WebKit 拒絕（`notHeld`）時沒有回答，`unknown`、`seen`、`unconfirmed` 的說明句不再說回答可能來自 service worker；其他失敗照舊。
- 第 9 列：讀回頁面的受控紀錄只在期限之內做，過了期限判為 `unknown`；讀回之後再檢查一次取消；補上取消分支的測試。`awaitCompletion` 改成 internal，測試才能直接驅動它。
- 第 14 列：受控紀錄只認 `no:none`（頁面對不受控的分頁只寫這一種）與 `yes:<判定>`，其他 `no:` 記錄判為 `unknown`。
- 第 16 列：`withServiceWorker` 與受控紀錄解析的說明跟上 fix4、fix5。
- 第 4 列（e2e）：開視窗前記下 Safari 已開的視窗，之後只收養、只關閉新開的那一個；`open` 失敗就停；問不到視窗或前景視窗就停，不再把查詢失敗當成沒有視窗。
- 第 11 列（e2e）：查舊註冊的頁面沒回答時照實報告，不再報成「已有註冊」。
- 第 15 列（e2e）：埠號先決定再建暫存目錄；選不到空埠時不再錯怪 `E2E_SAVE_PDF_PORT`；`check_workers` 不在子 shell 裡跑。
- 規格、CHANGELOG、CLAUDE.md 跟上。

## Non-Goals

- 不改其他錯誤訊息的開頭（fix4 的取捨照舊）。
- 不跑完整的跨模型 verify；e2e 的改動沒有在 Safari 上重跑，合併前由維護者決定要不要重跑。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `save-pdf`: 「save-pdf saves the displayed PDF without a request of its own」改寫。

## Impact

- Affected specs: `save-pdf`
- Affected code:
  - Modified: `Sources/SafariBrowser/Utilities/SavePDFFailure.swift`、`Sources/SafariBrowser/Utilities/TabPDFReader.swift`、`Tests/SafariBrowserTests/TabPDFReaderTests.swift`、`Tests/e2e-save-pdf.sh`、`CLAUDE.md`、`CHANGELOG.md`
  - New: (none)
  - Removed: (none)
