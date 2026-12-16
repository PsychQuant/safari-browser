<!--
這個變更是 #353 第三份驗證報告之後的修正（fix round 3）。規則同前：
- 每個 Example 有一個帶 `spec-example: <capability> / <Example title>` 標記的測試，逐列斷言。
- 沒有任何測試可以執行 /usr/bin/osascript、System Events、screencapture、Accessibility 或真的 Safari。
- 每個 commit 的 subject 以 (#353) 結尾。
-->

## 1. 先寫、先看到失敗的測試（不需要新程式就能編譯）

- [x] 1.1 `testPageStepsByWindowID`：`--first-match` 選到的分頁關掉、下一個也符合旗標的分頁補上位置。修正前：步驟照跑、沒有錯誤（測試失敗）。
- [x] 1.2 `testMissesOfWindowLevelCommandsUnderAProfile`：視窗還在、屬於該 profile、沒有分頁時清單是 `(the window has no tabs)`。修正前：空清單（測試失敗）。
- [x] 1.3 `testTheAnchoredURLReadWithoutStepChecksIsTheScriptSentBefore`：沒有步驟檢查的 anchored 讀取腳本與之前逐字相同。修正前：少了縮排（測試失敗）。
- [x] 1.4 `testTabSwitchScripts`：`pdf` 指名分頁時 `set pdfPageURL to URL of _t`，第一個區塊不再讀視窗的目前分頁。修正前：測試失敗。

## 2. 步驟的第三項檢查

- [x] 2.1 實作：`stepChecks(for:named:)` 以 `exactURLGuardClause(matchedURL)` 比對；沒有可比對的網址時拒絕。upload 對話框腳本的 guard 用同一個。
- [x] 2.2 測試：Example「checks of a step in a named tab」新增的三列（document-targeting，requirement「Window-level commands act on the window they resolved」）：`--first-match` 的鄰居、指名分頁左邊的分頁被關（指名的是最後一個／不是最後一個）。標記 `spec-example: document-targeting / checks of a step in a named tab`。
- [x] 2.3 測試：Example「page steps by window id」新增的一列與改寫的一列（screenshot，requirement「Screenshot command accepts full TargetOptions」）。標記 `spec-example: screenshot / page steps by window id`。
- [x] 2.4 測試：Example「native upload by window id」改寫與新增的列（file-upload，requirement「Upload command accepts full TargetOptions on all execution paths」）：對話框腳本對仍符合旗標的另一個網址以 9001 結束；9003／9002 之後 stderr 的提示在帶標記的測試裡斷言。標記 `spec-example: file-upload / native upload by window id`。

## 3. pdf、清單、腳本文字、元素位置

- [x] 3.1 實作與測試：`pdf` 匯出腳本從綁定的分頁讀網址。Example「export script by window id」（pdf-export，requirement「PDF export command accepts full TargetOptions」）。標記 `spec-example: pdf-export / export script by window id`。
- [x] 3.2 測試：Example「save-dialog advice after a failed export」補上逾時那一格。標記 `spec-example: pdf-export / save-dialog advice after a failed export`。
- [x] 3.3 實作：`windowIDMiss` 對沒有分頁的視窗回 `windowWithoutTabsNote`；anchored 讀取腳本還原縮排。
- [x] 3.4 實作與測試：`ScreenshotCommand.readElementBounds`；`applyElementCrop` 經它讀取。
- [x] 3.5 文字：頁面步驟的錯誤、還原捲動的警告、Accessibility 錯誤列出所有目標旗標。

## 4. 文件與紀錄

- [x] 4.1 `README.md`、`CHANGELOG.md`、`CLAUDE.md`：沒有 Accessibility 時的行為、第三項檢查的比對、`pdf` owner check 的界線、上一輪漏改的字句；三段 spec 來源註解補回。
- [ ] 4.2 #391、#395 補記不在這裡修的列；更正上一輪 Implementation Complete 的兩節；issue 正文的 Key Decisions。

## 5. Mutation 清單

每一列是「把這一輪的一個行為改回去」，在第二台 Mac 上對 `WindowLevel*`、`WindowPinCommandTests`、`CommandParsingTests`、`WindowBoundsAndNameTests` 跑過；每一列都有測試失敗，沒有一列讓建置失敗。p2 第一次跑時沒有測試失敗，補了斷言之後才被抓到。p7、p8 是第三份驗證報告第 9 列預測會存活的。

| # | 改回去的行為 | 檔案 | 失敗的測試 |
| --- | --- | --- | --- |
| p1 | a step compares with the flag, not with the URL the resolution read | `SafariBridge+WindowLevel.swift` | `testPageStepsByWindowID`, `testTheElementBoundsReadMakesTheChecksOfTheCapture`, `testNativeUploadByWindowID` |
| p2 | a step with no URL to compare with runs unchecked | `SafariBridge+WindowLevel.swift` | `testChecksOfAStepInANamedTab` |
| p3 | the upload dialog script compares with the flag | `UploadCommand.swift` | `testNativeUploadByWindowID` |
| p4 | pdf reads the page URL from the window's current tab after the checks | `PdfCommand.swift` | `testExportScriptByWindowID`, `testTabSwitchScripts` |
| p5 | a window with no tab left lists nothing under --profile | `SafariBridge.swift` | `testMissesOfWindowLevelCommandsUnderAProfile` |
| p6 | the anchored URL read loses its indentation | `SafariBridge.swift` | `testTheAnchoredURLReadWithoutStepChecksIsTheScriptSentBefore` |
| p7 | the element-bounds read runs without the pageStep wrapper | `ScreenshotCommand.swift` | `testTheElementBoundsReadMakesTheChecksOfTheCapture` |
| p8 | the element-bounds read runs in the front window | `ScreenshotCommand.swift` | `testTheElementBoundsReadMakesTheChecksOfTheCapture` |
| p9 | the element-bounds read carries no checks | `ScreenshotCommand.swift` | `testTheElementBoundsReadMakesTheChecksOfTheCapture` |
| p10 | the element crop reads the bounds without readElementBounds | `ScreenshotCommand.swift` | `testRunStartsFromTheResolvedCapture` |
| p11 | the page-step error does not say the position may have changed | `ScreenshotCommand.swift` | `testChecksOfAStepInANamedTab` |
