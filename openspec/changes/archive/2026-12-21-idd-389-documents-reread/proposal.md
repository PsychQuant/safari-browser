## Why

#389 的程式（PR #429）已合併：`documents` 在列舉途中有分頁關掉時重讀。診斷時的環境沒有 Spectra，規格變更先欠著。verify 第 2 輪的 Scope Check 要求合併前補上，內容要涵蓋 `document-listing` 和 `window-enumeration`。

其中一點要維護者決定（verify 的 F2、F12）：一個視窗在列舉中被讀到兩次時，`window-enumeration` 寫「SHALL fail the command」，程式則讓 `documents` 重讀。維護者 2026-12-21 決定保留重讀、改規格（#389 comment 7909684123）。

這個變更同時帶 verify 的 F1 與 F7：放棄重讀時的錯誤訊息原本一律寫「on each of 3 reads」，三次失敗混了兩種原因時次數不對。

## What Changes

- `document-listing` 新增 requirement：`documents` 與 `exec` 的 `documents` 步驟在兩種失敗（-1719／-1728，或一個視窗被讀到兩次）時重讀，最多 3 次；放棄時的錯誤寫什麼；其他失敗不重讀；會解析目標的指令不適用。
- `window-enumeration`「The enumeration decoder fails closed」：一個視窗被讀到兩次的清單仍被拒絕、不回傳任何視窗；它讓指令失敗，例外只有上面兩個只列清單的呼叫端。
- 程式：放棄時的錯誤訊息分別寫出兩種失敗的次數（F1）；CHANGELOG 與 docstring 的兩句改準（F7）。

## Non-Goals

- 不改重讀的條件與次數。
- 不處理 verify 的 F3、F5、F6、F8 到 F11。
- F4（在真的 Safari 上重現）沒有做；issue 因此仍開著。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-listing`: 新增「The document list is read again when it changed during the read」。
- `window-enumeration`: 「The enumeration decoder fails closed」改寫一句。

## Impact

- Affected specs: `document-listing`、`window-enumeration`
- Affected code:
  - Modified: `Sources/SafariBrowser/SafariBridge.swift`（`listAllWindowsRereadingOnChange` 的錯誤訊息與 docstring）、`Tests/SafariBrowserTests/DocumentsRereadTests.swift`、`CHANGELOG.md`
  - New: (none)
  - Removed: (none)
