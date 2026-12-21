## Why

`idd-389-documents-reread` 封存之後才送跨模型審查（Codex），審出規格裡兩處不對。封存的 change 不再修改，所以放在這個新的 change。

1. `window-enumeration`「The enumeration decoder fails closed」的第一句仍寫「SHALL otherwise fail the command」，與同一個 requirement 後面寫的重讀例外矛盾：第一次讀到一個視窗兩次、第二次讀成功時，`documents` 回傳第二次的清單，指令沒有失敗。
2. `document-listing` 新的 requirement 說分頁新開時「the list then lacks that window's last tab」。這只在分頁開在計數與讀取之間時成立；開在該視窗的分頁讀完之後，少的是新開的那個。同一個 requirement 對分頁關掉的時間點也寫得太寬。

## What Changes

- `window-enumeration`：第一句改成「拒絕這份清單」，並寫明被拒絕的清單讓指令失敗，例外只有後面那一項；例外不得類推到其他呼叫端或其他拒絕原因。
- `document-listing`：分頁關掉與分頁新開的兩句各寫出時間點。
- 程式的註解、docstring、CHANGELOG 與測試斷言跟著改（同一張 PR 的前一個 commit）。

## Non-Goals

- 不改行為。
- 審查另指出執行期訊息「If the same error comes back every time, Safari has a tab or window it cannot read」把一種可能說成確定。那是 PR #429 已合併的訊息，不在這裡改。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `window-enumeration`: 「The enumeration decoder fails closed」改寫兩句。
- `document-listing`: 「The document list is read again when it changed during the read」改寫兩句。

## Impact

- Affected specs: `window-enumeration`、`document-listing`
- Affected code:
  - Modified: `Sources/SafariBrowser/SafariBridge.swift`（註解與 docstring）、`Tests/SafariBrowserTests/DocumentsRereadTests.swift`、`CHANGELOG.md`
  - New: (none)
  - Removed: (none)
