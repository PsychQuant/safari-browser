## Problem

#353 的第三份驗證報告（六個 reviewer，含第二個模型家族）判定 FAIL：1 個 Blocking、17 個 In-scope fix。

1. **Blocking**：在指名分頁上執行的步驟，第三項檢查用的是旗標本身（`--url`、`--url-exact`、`--url-endswith`）。補上同一位置的鄰居分頁若也符合旗標（`--first-match` 有多個匹配時），三項檢查都通過，步驟在鄰居上執行；規格與 CHANGELOG 卻寫「第三項檢查能分辨鄰居」。
2. 沒有 Accessibility 時，`screenshot` 的 `--profile`（單獨）、`--url-exact`、`--url-endswith`、`--url-regex` 現在失敗（以前截最前面的視窗），沒有任何地方寫明，錯誤文字也只提 `--window N`。
3. `pdf` 的匯出腳本在檢查並切換分頁之後，才另外讀「視窗目前分頁」的網址當作之後比對的依據；中間換了分頁，之後的 owner check 會一直對著錯的頁面通過。
4. 小項：`--profile` 下視窗沒有分頁時 miss 的清單是空的；`wait` 的 anchored 讀取腳本少了縮排；元素位置讀取只有形狀檢查；兩個帶標記的測試少斷言；指名分頁左邊的分頁被關掉時錯誤文字指向沒發生的事；還原捲動失敗的警告沒提截圖可能不是原本的頁面；file-upload Example 兩列與 requirement 不一致；pdf owner check 的文字與 README 的界線；三段 spec 的來源註解在封存時掉了。

## Root Cause

上一輪把 `close`／`pdf` 第一個動作用的網址檢查（仍符合旗標）直接拿來當步驟的第三項檢查。那個檢查回答的是「這個位置的分頁還符合使用者說的條件嗎」，不是「這還是當初找到的那個分頁嗎」；分辨鄰居需要後者。`pdf` 的網址讀取與 upload 對話框腳本是同一個缺口，上一輪只修了 upload。

## Proposed Solution

- 步驟的第三項檢查改為比對解析時讀到的網址（四個 URL 旗標都是，區分大小寫，超過 2,000 字元比前 2,000 字元）；upload 對話框腳本的第一個區塊用同一個比對。第一個動作的網址檢查（`close`、`pdf` 的匯出腳本、upload 的分頁腳本、`open`）維持「仍符合旗標」，那是這張 issue 第一輪就寫下的行為。
- `pdf` 的匯出腳本在指名分頁時，從剛綁定並檢查過的分頁讀頁面網址。
- 規格寫明：有目標旗標的 `screenshot` 需要 Accessibility，沒有就失敗、不改截最前面的視窗；「Hidden window capture」那條 requirement 描述的後備仍是 #382。錯誤文字列出所有目標旗標。
- 其餘小項照報告逐項修；元素位置讀取抽成 `readElementBounds`，由測試執行。

ASSUMPTION（無人值守的選擇，維護者可以推翻）：

- 頁面在解析與步驟之間改了自己的網址（轉址、頁面寫入 fragment）時，`screenshot --full`／`--element` 與 native upload 現在會以指名分頁的錯誤停下。這是 fail-closed 的一側；真實頁面在這幾步之間會不會這樣，沒有量過，列入真機驗收清單。
- 網址完全相同的兩個分頁仍然分不出來（Safari 的 AppleScript 沒有分頁的穩定 id），規格照實寫。

## Non-Goals

- Accessibility 一側以視窗 id 找視窗、截圖當下不再檢查分頁、視窗名稱含孤立代理字元：記到 #391。
- `close` 腳本的兩個既有分支、兩個敘述之間的 -1719：記到 #395。
- 上一個 change 的 tasks.md 說「測試無法先寫」說過頭了（封存後不改它）：這一輪能先編譯的測試先寫、先看到失敗（四個），其餘以 mutation 確認。

## Success Criteria

- `--first-match` 的鄰居補位測試在修正前不報錯、修正後報錯。
- 四條 MODIFIED requirement 的 Example 每一列都有帶標記的測試斷言。
- 這一輪的 mutation 每一個都由具名測試抓到，清單在 tasks.md。
- 完整測試通過；`spec-change.py links` 與 `archived` 通過。

## Impact

- Affected specs: document-targeting、screenshot、file-upload、pdf-export（各一條）
- Affected code: `SafariBridge.swift`、`SafariBridge+WindowLevel.swift`、`Commands/ScreenshotCommand.swift`、`Commands/UploadCommand.swift`、`Commands/PdfCommand.swift`、`Utilities/Errors.swift`；`Tests/SafariBrowserTests/WindowLevel*.swift`；`README.md`、`CHANGELOG.md`、`CLAUDE.md`
