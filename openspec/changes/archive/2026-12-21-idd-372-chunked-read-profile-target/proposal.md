## Why

#372 的程式（PR #430）改了 `--profile` 下分段讀取大型 JavaScript 結果時每一趟打到哪個視窗，規格還停在舊的說法：`document-targeting`「Document not found surfaces discoverable error」的例外清單寫「The bridge's dropping of the profile on those reads stays tracked in #372」。診斷時這個環境沒有 Spectra，規格變更依維護者的決定先欠著，合併前補上。verify 的 Scope Check 列出要寫的內容：那一句例外、「解析一次」的規則、miss 改寫 `window id W`、`snapshot --profile` 兩次讀取各自解析、沒有視窗 id 的記錄怎麼處理。

## What Changes

- 新增一個 requirement：帶 profile 的位置式目標在存放結果之前於該 profile 內解析一次，之後每一趟（存放、讀長度、分段、清除）都打到解析出來的視窗；存放不再另外套一次 profile。
- 改寫例外清單的那一句：分段讀取的後續讀取不再是「還沒傳 profile」的呼叫端；只有記錄沒有視窗 id 時，那些讀取的 miss 仍列出所有 profile 的分頁。
- 只寫 branch 上已有、且測試涵蓋的行為。verify 的 F1（沒有 id 的記錄改成直接失敗）是另一件事，不在這裡。

## Non-Goals

- 不改程式行為。
- 不處理 verify 的 F1、F3 到 F11（各自另案）。
- 沒有在真的 Safari 上跑過；這一點照舊。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: 新增「A large JavaScript result under a profile is read from the window it was stored in」；「Document not found surfaces discoverable error」改寫例外清單中的一項。

## Impact

- Affected specs: `document-targeting`
- Affected code:
  - Modified: `CHANGELOG.md`、`CLAUDE.md`（各補一個子句，verify 的 F2）
  - New: (none)
  - Removed: (none)
- 對應的程式與測試已在同一個 branch：`Sources/SafariBrowser/SafariBridge.swift`（`doJavaScriptLarge`）、`Tests/SafariBrowserTests/ChunkedReadProfileTargetTests.swift`。
