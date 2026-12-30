## Why

`upload --native` 用鍵盤把路徑打進「前往檔案夾」面板：Cmd+Shift+G、貼上文字、Return。面板沒有出現或焦點換了就失敗（#67、#101），等待用固定的秒數（#171），按下確認之前沒有看選到的是哪一個檔（#169）。

## What Changes

- 檔案以 URL 放進剪貼簿，用輔助使用權限選 Safari「編輯」選單的「貼上」，面板還開著時按具名的「打開」或「上傳」。不送按鍵，也不開「前往檔案夾」。
- 剪貼簿的全部項目與型別先讀下來，結束時放回；期間有別的內容進去就保留。同一個使用者一次只有一個原生上傳。
- 點欄位、貼上、確認在同一個 worker 程序裡做完。它先查視窗、分頁與網址，都對了才把視窗叫到前面、點欄位，所以頁面換掉時不會留下開著的面板。
- 按下確認之前讀面板選到的檔；讀不到、選到別的、不只一個，就不按。頁面收到那個檔才算成功，而且只看這一件：回報錯誤之前先再問頁面一次。面板被取消時立刻結束。
- 等待改成看得到的狀態，不等固定的秒數。時間到時的錯誤與說明照 #518、#548。
- 視窗一律以 id 指名，沒有給目標時也是。Safari 不給 id 時不開面板。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: 原生上傳怎麼選檔、剪貼簿、視窗與頁面的檢查、成功的條件
- `non-interference`: 警告的內容改成面板與剪貼簿；只剩 `pdf` 送按鍵
- `document-targeting`: 原生上傳的分頁檢查由點擊改到 worker；沒有 id 時停下
- `blocking-dialog-probe`: 例外說的是 worker，不是點擊那一步
- `pdf-export`: 剪貼簿怎麼放回去的條文移到這裡，只剩它把路徑打進面板

## Impact

- Affected specs: file-upload, non-interference, document-targeting, pdf-export, blocking-dialog-probe
- Affected code:
  - New: Sources/SafariBrowser/Utilities/FileURLClipboard.swift, Sources/SafariBrowser/Utilities/NativeUploadRunner.swift, Sources/SafariBrowser/Utilities/NativeUploadScript.swift, Sources/SafariBrowser/Utilities/NativeUploadSelectionProbe.swift, Sources/SafariBrowser/Utilities/NativeUploadTargetConstraint.swift, Sources/SafariBrowser/Utilities/NativeUploadWorker.swift
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/SafariBridge+WindowLevel.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/SafariBrowser.swift, Sources/SafariBrowser/Utilities/CLIExecution.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/PerformanceTrace.swift, Makefile
  - Removed: (none)
