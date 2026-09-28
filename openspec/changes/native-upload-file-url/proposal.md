## Problem

#101 的原生上傳仍依賴 Go-to-Folder 鍵盤序列；面板未出現或焦點變更會造成 #67 的失敗。原生 file URL 剪貼簿與具名 AX 動作已完成特殊路徑實測，可正式取代此序列。

## Root Cause

檔案路徑以文字而非檔案 URL 交給系統，必須額外叫出路徑輸入 sheet；成功也未以頁面實際選取結果驗證。

## Proposed Solution

原生上傳改用完整剪貼簿快照、NSURL 物件、AX Paste 與必要時具名 Upload。單一有界腳本綁定原視窗、頁面與 input，驗證完成後才回報成功；錯誤與逾時仍還原可確認屬於本次的剪貼簿。

## Success Criteria

- 原生上傳沒有鍵盤／滑鼠事件及 Go-to-Folder 路徑。
- 隱藏／特殊字元路徑、大檔案、完整 targeting 與 JS 上限契約維持。
- 失去焦點、身分變更、選取不符、額外面板及逾時均明確失敗，不重送確認。
- 使用者剪貼簿多項目／型別可還原，較新內容可保留；警告仍在原生干擾前送往 stderr。

## Capabilities

### New Capabilities

無。

### Modified Capabilities

- `file-upload`: 原生 file URL Paste、具名確認、選取結果驗證與剪貼簿生命週期。
- `non-interference`: 原生上傳改成焦點／面板／剪貼簿干擾，保留具名例外但不再宣稱控制鍵盤。

## Impact

UploadCommand、上傳專用剪貼簿 helper、Swift 回歸與本機驗收腳本、CLI 說明、docs/operation-paths.md、CHANGELOG 與上述兩份規格。PDF 路徑由 #102 獨立處理。

## 審查補充

R2 要求事件當下保存檔案交付證據、拒絕資料夾欄位，並補實際 WebKit 頁面事件順序與負時間邊界測試；仍屬同一原生單檔上傳範圍。

## #169 補充

共用 #101 單一流程，將確認前的選取證據改為直接 C AX 讀取；支援已實測的 ColumnView、ListView、IconView 並拒絕未知模式。新增 NativeUploadSelectionProbe.swift 與 NativeUploadWorker.swift，前者負責有界唯讀選取證明，後者以固定結構請求執行既有腳本，不接受任意程式碼。擴充 file-upload 規格、相關測試及效能證據；不改 PDF 或 JS 上傳。

## #179 原生目標條件補充

原生 resolver 結果沒有攜帶原 URL matcher。上傳流程將從 scoped TargetDocument 保留封閉的 NativeUploadTargetConstraint，跨固定 request 傳遞，並在建立頁面 owner／任何檔案動作前，以 native bridge 重驗原條件。影響限上傳、request／worker／script 與相關測試；不改一般 JS 的 retry，也不改跨指令狀態快取。

## #171 依證據就緒取代固定停頓

貼上後固定100 ms不能證明選取就緒，也讓已就緒的路徑固定多等。沿用同一原生流程，先將完整可讀但零選取區分成 PENDING；未知、錯檔與歧義仍拒絕。立即以完成憑證或原生選取前進，只有 PENDING 才在原剩餘時間內重查，不重送 Paste、不放寬確認前檢查。影響 NativeUploadSelectionProbe、NativeUploadScript、其 adapter／worker tests 與 file-upload 規格；共用 #101 的同 fixture 原生驗收。PDF、截圖、顯式 wait／jitter 與故障恢復僅留在 #171 盤點，這次不修改。

## R3 原始目標與最終確認修正

審查重現 profile-only／profile＋window 在 collapse 後丟失 profile 和 stable window ID；改由 UploadCommand 的唯讀準備邊界直接使用原始 target／profile，只解析一次並把 typed constraint 送入 request。最後一次原生選取後補完整 owner 重驗，並重新讀取 receipt；若其間已交付，直接進只讀完成，不再公告或確認。此為 #179 與既有確認契約的必要修正，不縮小原條件範圍。
