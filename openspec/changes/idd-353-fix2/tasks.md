<!--
這個變更是 #353 第二輪驗證之後的修正（fix round 2）。規則同前兩個變更：
- 每個 Example 有一個帶 `spec-example: <capability> / <Example title>` 標記的測試，逐列斷言。
- 沒有任何測試可以執行 /usr/bin/osascript、System Events、screencapture、Accessibility 或真的 Safari。
- 每個 commit 的 subject 以 (#353) 結尾。
- 測試先寫、先看到它失敗，再寫程式。
-->

## 1. 在指名分頁上執行的步驟：三項檢查

- [ ] 1.1 測試（先紅）：Example「checks of a step in a named tab」（document-targeting，requirement「Window-level commands act on the window they resolved」）。逐列：鄰居補上位置、換了目前分頁、換了網址、`--url-regex` 仍匹配但網址不同、以位置指名的分頁沒有網址檢查、視窗沒有分頁、分頁數少於位置時是 document-not-found。標記 `spec-example: document-targeting / checks of a step in a named tab`。
- [ ] 1.2 測試（先紅）：Example「page steps by window id」新增的五列（screenshot，requirement「Screenshot command accepts full TargetOptions」）。標記 `spec-example: screenshot / page steps by window id`。
- [ ] 1.3 測試（先紅）：Example「tab switch scripts」新增的兩列（document-targeting，requirement「Tab auto-switch before keystroke dispatch」）與 Example「native upload by window id」新增的四列（file-upload，requirement「Upload command accepts full TargetOptions on all execution paths」）（讀與點之間換網址、`--url-regex` 的讀取、分頁關掉時讀取是 document-not-found、對話框腳本只讀一次網址）。標記 `spec-example: document-targeting / tab switch scripts`、`spec-example: file-upload / native upload by window id`。
- [ ] 1.4 實作：`SafariBridge.AnchoredStepChecks`，由 `doJavaScript`／`getCurrentURL` 傳到 anchored 腳本（分頁還在 → 目前分頁 → 網址檢查）；`pageTarget`／`clickTarget` 的呼叫端帶上檢查；`UploadCommand.nativeUploadPlan` 拿掉 Swift 端的比對；`ScreenshotCommand.pageStep` 把 9003 轉成 document-not-found、9001 的文字涵蓋兩種原因。
- [ ] 1.5 假 Safari：`_w` 上的分頁數檢查與 `set _t to tab T of _w`。

## 2. 每個目標旗標都算目標

- [ ] 2.1 測試（先紅）：Example「every targeting flag is a target」（document-targeting，同一條 requirement）。標記 `spec-example: document-targeting / every targeting flag is a target`。
- [ ] 2.2 測試：Example「cases that keep the position」改寫的兩列（`screenshot --profile Work`、`pdf` 以位置指稱而視窗已關）與 Example「geometry read by window id」（list、source form）。
- [ ] 2.3 實作：`ScreenshotCommand.resolveCaptureTarget` 以 `TargetOptions.hasExplicitTarget` 或 `--profile` 判定；`pageTarget(capture:options:)` 的說明更新。

## 3. upload 對話框腳本、pdf、screenshot 的還原

- [ ] 3.1 測試：Example「front window check before every keystroke」不變的斷言仍通過；第一個區塊在綁定分頁之後讀一次 `uploadPageURL`，網址檢查用這個變數，之後沒有第二次讀取。
- [ ] 3.2 測試與實作：對話框腳本第一個區塊回報 9002／9003 時，document-not-found 之後 stderr 有「可能有檔案對話框開著」的提示（`runNativeUpload` 的 `warn`）。
- [ ] 3.3 測試與實作：`PdfCommand.runExportScript(_:run:)`（或等價的 seam）讓測試執行 `exportNative` 的包裝；Example「export script by window id」（pdf-export，requirement「PDF export command accepts full TargetOptions」）的 9003／9002 兩列改由它驗證。標記 `spec-example: pdf-export / export script by window id`。
- [ ] 3.4 測試：Example「save-dialog advice after a failed export」改寫後的四列。標記 `spec-example: pdf-export / save-dialog advice after a failed export`。
- [ ] 3.5 測試與實作：`screenshot --full` 的頁面步驟抽成 `run()` 呼叫的函式（讀尺寸、捲到頂、還原捲動），測試直接執行；還原失敗時 stderr 一行、不失敗。
- [ ] 3.6 target-changed 第二階段的文字（Example「what a target-changed error says」）。標記 `spec-example: document-targeting / what a target-changed error says`。

## 4. `--profile` 下的 miss 只給視窗層級的指令

- [ ] 4.1 測試（先紅）：`get url --window-id W --profile P` 與 `js --window-id W --profile P` 在視窗於解析後關掉時，miss 的 pattern 沒有 ` (profile: "P")`、清單是一則 note（base 的文字）；視窗層級指令的 Example「misses of window-level commands under a profile」（requirement「Document not found surfaces discoverable error」）仍逐列通過，並補上三個沒斷言的格子（兩列的 pattern、沒有 `--profile` 時清單恰為一則 note）。標記 `spec-example: document-targeting / misses of window-level commands under a profile`。
- [ ] 4.2 實作：`notFoundError(for:profile:windowLevel:)`；`runTargetedAppleScript` 預設不列清單，視窗層級的呼叫端明示。

## 5. Mutation、文件、封存

- [ ] 5.1 先跑第二輪報告預測會存活的 mutation（第 5 列三個、第 15 列三個），記下結果；修正後每個 mutation 由有名字的測試抓到。清單（mutation、位置、抓到它的測試）寫在本檔末尾。
- [ ] 5.2 `README.md`、`CHANGELOG.md`、`CLAUDE.md`、`screenshot --help`／`TargetOptions` 的說明。
- [ ] 5.3 #395 補上不在這裡修的四列；#233 補一則更正；更正第一輪修正的 Implementation Complete 兩節。
- [ ] 5.4 完整測試（第二台 Mac），`spec-change.py links`、`archived`。
