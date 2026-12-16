## Problem

#353 的第二輪驗證（issue 上的 Verify 報告，29 列）判定 FAIL。兩個 Blocking 都是第一輪修正在封存之後補的 commit 帶進來的：

1. `screenshot` 只給 `--profile`、`--url-exact`、`--url-endswith` 或 `--url-regex` 時不再解析這些旗標，直接截 Safari 最前面的視窗並以 0 結束；在這之前，旗標沒有匹配、匹配多個、或 profile 沒有視窗都會先失敗。
2. `screenshot --full`／`--element` 對以網址找到的分頁，每個頁面步驟只檢查「位置 T 仍是目前分頁」。那個分頁被關掉、右邊的分頁補上位置 T 並成為目前分頁時，步驟安靜地在鄰居分頁上執行。

其餘要修的列：

3. 指名的分頁已不在、視窗還有別的分頁時，回報成「不再是目前分頁」，不是 document-not-found（三條 requirement 與文件都寫 document-not-found）。
4. `--profile` 之下視窗 id 目標的 miss 清單，也改到了 #353 範圍之外的指令（`get url`、`get title`、`get source` 與所有執行 JavaScript 的指令）。
5. `pdf` 把 9002／9003 轉成 document-not-found 的包裝沒有任何測試執行。
6. native `upload` 的點擊只檢查目前分頁、不檢查網址；讀取對 `--url-regex` 用比對話框腳本寬的規則；對話框腳本在檢查之後才另外讀一次頁面網址；點擊之後的「分頁不在」沒有帶「可能有檔案對話框開著」的提示。
7. 規格文字與實作不符的幾處：`pdf` 的 owner check 在儲存面板出現之前就會以自己的錯誤停下；以位置指稱時 `pdf` 的腳本沒有存在檢查；`pdf` 的提示 Example 有一列產生不出來；target-changed 的第二種文字在分頁本來就是目前分頁時不精確。
8. `screenshot --full` 的捲動位置還原失敗時沒有任何訊息。
9. 封存後的四個 commit 改了已封存的 `idd-353-fix1`。

## Root Cause

第一輪修正把「步驟在解析固定下來的分頁上執行」做成只檢查位置與目前分頁；Safari 沒有穩定的分頁 id，關掉目前分頁之後由鄰居補上同一個位置並成為目前分頁，兩項檢查都通過。以網址找到的分頁手上其實有第三項證據（網址），`close`、`pdf` 的腳本用了，讀、點與頁面步驟沒有用。「分頁還在不在」排在「是不是目前分頁」之後，所以少了分頁時永遠先得到後者。

`screenshot` 的四個旗標原本「驗過但忽略」（解析只用在頁面步驟，截的仍是最前面的視窗）。第一輪修正為了不讓頁面步驟與截圖落在不同視窗，把解析整個拿掉，連帶拿掉了驗證；而且是在封存之後改的，沒有經過 proposal。

## Proposed Solution

- **每個目標旗標都算目標。** `screenshot` 把 `--url-exact`、`--url-endswith`、`--url-regex` 與單獨的 `--profile` 都當成目標：先解析，失敗就失敗，截的是解析到的視窗。「維持位置」的封閉清單從三種變兩種。這同時完成 #233 第 2 項中 `screenshot` 的部分。
- **在指名分頁上執行的步驟做三項檢查，同一段腳本、固定順序**：分頁還在（否則 document-not-found）→ 仍是目前分頁 → 以網址找到的分頁仍通過網址檢查（`--url-regex` 比對解析時讀到的網址）。適用於 `screenshot` 的頁面步驟與 native `upload` 的讀取與點擊；對話框腳本的第一個 Safari 區塊本來就做這三項。`upload` 讀取之後在 Swift 另做的一次較寬的比對拿掉。
- **對話框腳本只讀一次頁面網址**：綁定分頁之後讀進 `uploadPageURL`，網址檢查與之後每一次 owner check 都用這個值。
- **點擊之後的 document-not-found 帶提示**：對話框腳本第一個區塊回報視窗或分頁不在時，stderr 加一行「可能有檔案對話框開著，重試前先關掉」。
- **`--profile` 下列出該 profile 視窗的 miss 只給視窗層級的指令。** 其他指令維持 base 的文字。規格本來就這樣寫，這一項只改程式與測試。
- **`pdf`**：包裝抽成可由測試執行的函式（腳本執行者是參數）；規格寫明 owner check 從第一個 Safari 區塊結束起就可能以自己的錯誤停下、以位置指稱時沒有存在檢查；Example 拿掉產生不出來的那一列。
- **`screenshot --full`**：捲動位置還原失敗時在 stderr 說一句，截圖保留、不因此失敗。頁面步驟抽成 `run()` 呼叫的函式，測試直接執行它們。
- **封存**：`idd-353-fix1` 還原成封存當時的內容；那四個 commit 寫的 requirement 文字由這個 change 的 delta 承接。

ASSUMPTION（無人值守的選擇，維護者可以推翻）：

- `screenshot --url-exact X`（以及另外三個旗標）以前截最前面的視窗，現在截 X 所在的視窗；X 在背景分頁時與 `--url` 一樣拒絕。這是行為變更，寫進 CHANGELOG。
- 這一輪對 upload 對話框腳本的修改（只讀一次網址、點擊之後的提示）只經過讀碼、編譯與假 Safari，沒有在 System Events 上執行，列入真機驗收清單。

## Non-Goals

- 以下四列不在這裡修，記到 #395：owner check 連 fragment 一起比對（第 7 列）、假 Safari 與 AppleScript 的差異（第 17 列）、`--url-regex` 下逾時錯誤文字含分頁網址（第 19 列）、owner check 與確認點擊之間的往返（第 20 列）。各自需要真機量測或獨立的設計決定。
- Accessibility／CoreGraphics 一側以視窗 id 找視窗仍是 #391。
- 不在真的 Safari、System Events、`screencapture` 或 Accessibility 上執行任何東西。

## Success Criteria

- 六條 MODIFIED requirement 的每個 Example 都有帶標記的測試逐列斷言。
- 第 2 列報告指定的那個測試（關掉分頁、鄰居補上）在修正前的 commit 上不報錯，修正後報錯。
- `screenshot --profile <不存在>`、URL 旗標沒有匹配、匹配多個，在讀任何 geometry 之前失敗。
- 報告預測會存活的 mutation（第 5、15 列）先跑過，確認存活，修正後被有名字的測試抓到；mutation 清單連同測試名寫在 tasks.md。
- 完整測試在第二台 Mac 上通過；`spec-change.py links` 與 `archived` 通過。

## Impact

- Affected specs: document-targeting（三條）、screenshot、file-upload、pdf-export
- Affected code: `Sources/SafariBrowser/SafariBridge.swift`、`SafariBridge+WindowLevel.swift`、`Commands/ScreenshotCommand.swift`、`Commands/UploadCommand.swift`、`Commands/PdfCommand.swift`、`Utilities/Errors.swift`；`Tests/SafariBrowserTests/WindowLevel*.swift`；`README.md`、`CHANGELOG.md`、`CLAUDE.md`
