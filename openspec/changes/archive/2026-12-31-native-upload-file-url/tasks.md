## 1. 獨立基礎元件

- [x] [P] 1.1 實作有界剪貼簿 lease（FileURLClipboard）供 Upload file via file dialog 使用；以私人 pasteboard 的多項目／多型別、file URL、快照拒絕、還原與較新內容保留測試，先 RED 再 GREEN。
- [x] [P] 1.2 實作單一原生腳本（NativeUploadScript）與實際選取完成檢查，履行 Native file confirmation authorization 與 Native upload does not mistake existing selection for completion、Native file timestamp representation is verified with WebKit；以 script compile、目標／截止／剪貼簿拒絕及 metadata 判定測試確認沒有 HID／default-button fallback。

## 2. CLI 整合

- [x] 2.1 整合上傳 lease 與腳本，履行 Upload command accepts full TargetOptions on all execution paths、Explicit opt-in for interfering operations 與 Interference warning on stderr；以 interpreter 順序、錯誤／逾時、原有路由及 JS 大小上限測試驗證相容行為。
- [x] 2.2 更新 help、CHANGELOG、盤點與 file-upload／non-interference 規格，精確描述 AX、焦點、剪貼簿與完成語意；執行 Spectra validate 與文件交叉檢查。

- [x] 2.3 履行 Native upload records delivery before page handlers consume the input 與 Native upload rejects directory selectors：以真實 WebKit 先重現 change handler 清空／替換／改 URL、負時間小數邊界，補初始化及開啟前 webkitdirectory 拒絕測試，再修正事件快照與完成檢查；同步修正文檔。

程序註記：1.1／1.2 初始子代理的 missing-type 編譯失敗不算行為 RED；第一次元件變異案例在初版之後補做。舊程式整合測試與後續缺陷回歸先 RED 再修正的紀錄保留，不能宣稱全程先測後寫。

- [x] 2.4 補齊 Native upload records delivery before page handlers consume the input 的 input 事件順序與面板關閉等待：真實 WebKit 先重現 input handler 三種變動，實際 AppleScript adapter 先重現 sheet 尚在分支，再同時監聽 input／change，交付後只讀等待並禁止再次確認。

## 2A. #169 原生選取與 worker

- [x] [P] 2.5 實作有界原生選取讀取器，履行 Native upload proves the selected path before confirmation；以 provider 測試驗證三種模式、file-reference URL、隱藏 Unicode 路徑、歧義與節點／深度／時間拒絕，保證不送 UI 動作。
- [x] [P] 2.6 實作固定請求的內部上傳 worker，履行 Native upload worker accepts only a bound request；以無 GUI 測試驗 schema／大小／父程序／image／deadline 拒絕及主執行緒橋接與明確診斷。
- [x] 2.7 完成原生證據與確認整合，履行 Native upload proves the selected path before confirmation 與 Native upload worker accepts only a bound request；以 interpreter／CLI 測試驗未知、變更及已交付不確認、錯誤 sentinel、逾時、MCP owned group 與 trace 相容，並以自有 GUI／相同 fixture 基準驗 IPC 與等待。

- [x] [P] 2.8 私有完成憑證：履行 Native upload completion rejects page state forgery，以真實 RED 重現 selection 修改、global 替換與外露 listener 偽造；閉包私有 metadata 驗證及原生 receipt 完整比對後，測試 observer 所見 metadata 不符時不釋出 token、裸 OK 不接受、toString 不洩露 token、cleanup 仍可刪除狀態。
- [x] [P] 2.9 自有負向與效能驗證：準備 Tests/native-upload-live.py 的 owned fixture runner（success/cancel/timeout 與分段 trace），以 12 項無 GUI harness 測試確認失敗／未知／未觀察面板不得計入成功，並檢查腳本與唯讀剪貼簿 helper 編譯；實際 GUI 與等效 System Events／AX 比較留在 3.1。

- [x] 2.10 釐清 private receipt 的事件觀察範圍：以真實 WebKit 重現較早 capture listener 改寫 FileList；區分可防的完成 state 偽造與頁面在觀察前修改檔案資料，保留既有錯誤 metadata 拒絕測試，修正規格及文件過度承諾。

- [x] [P] 2.11 以實際暫存路徑驗證 parent/probe 正規化契約，證實或反證 R2 的 /private 前綴拒絕疑慮，保留 symlink 置換拒絕測試。
- [x] [P] 2.12 確認公告必須回傳成功才可 AXPress；以 AppleScript adapter 驗 logger 拒絕時零確認、Swift bridge 及純函式測試驗 deadline／clipboard／標題拒絕，統一大小寫語意。

- [x] [P] 2.13 封閉原生 target constraint：以 NativeUploadTargetConstraint 和純函式／Codable 測試履行 Native upload preserves requested target constraints，驗四種 matcher、carried profile、未知／錯誤欄位拒絕及 positional nil。
- [x] [P] 2.14 捕捉前原條件守衛：為固定 NativeUploadScript 加 bridge 條件分支，使用真正 AppleScript adapter 證明非匹配 candidate 在 activation／input 前拒絕，無 constraint 不新增查詢。
- [x] 2.15 串接 typed constraint、request／worker／UploadCommand，補 lifecycle、schema 與 ObjC bridge 測試，確認原始條件未在 resolver 後遺失。

## 2B. #171 有界就緒與等待成本

- [x] 2.16 可辨識的 pending 選取：履行 Native upload waits only on proven pending selection，以 provider 行為 RED/GREEN 驗三種完整可讀空集合為 PENDING，缺失／錯檔／歧義／超界／已選但缺葉仍 UNAVAILABLE，並保留 worker context 前後 guard。
- [x] 2.17 貼上後立即觀察與有界重查：以實際產生的 AppleScript adapter 先 RED，再移除固定100 ms；驗立即就緒零等待、PENDING 有界重查、UNAVAILABLE 立即停止、取消／owner／前景／clipboard／deadline 拒絕，且確認前第二次 selection 及公告授權保留。
- [x] 2.18 同 fixture 的等待證據：記錄 adapter 前後觀察數、等待成本與成功率，證明立即 MATCH 不新增 AX traversal；執行相關回歸與規格驗證。原生三種檢視、特殊路徑、大檔及延遲就緒效能／成功率與3.1共用，未完成 GUI 時不得勾選3.1或宣稱原生收益。

- [x] 2.19 內部 worker 的 pacing 所有權：在正式 CLIExecution 邊界明確豁免 NativeUploadWorkerCommand，保持 parent upload 一次等待；malformed request 的原生 worker 測試先 RED（多等一次／診斷被覆蓋）再 GREEN，且不接觸剪貼簿或 UI。

- [x] 2.20 原始條件與單次原生解析：補齊 Native upload preserves requested target constraints 的 profile-only／window與z-order情境，以正式 UploadCommand 唯讀準備和 request round-trip 驗條件與首次 stable ID 不遺失，並涵蓋所有 matcher、無條件位置與歧義拒絕。
- [x] 2.21 最終選取後的 owner 與交付重驗：履行 Native upload rechecks delivery after final selection evidence，以實際 AppleScript adapter 先 RED 再 GREEN，驗讀取中四種 owner 變化零確認、晚到有效 receipt 與消耗 input 不再確認、晚到錯誤 metadata 拒絕；保留2次原生選取並更新量測限制。

## 2C. 併入目前的 main（2026-12-30）

- [x] 2.22 併入 main 並改寫 target 條件、錯誤階段、剪貼簿的保留順序與逾時的說法；規格 delta 對照現行規格重寫，並加上 document-targeting 與 pdf-export。
- [x] 2.23 worker 與 AppleScript 的網址比較用同一組資料對照；點欄位之前的檢查、視窗換順序、沒有 id、兩個上傳同時跑，都以測試固定。
- [x] 2.24 12-30 審查的修正：成敗只由頁面憑證決定、取消立刻結束、父程序結束時 worker 結束、不用標題認視窗、錯誤訊息照最後看到的寫；以執行腳本片段與真的 WebKit 測試固定。2.13 與 2.20 說的「Native upload preserves requested target constraints」已併入 file-upload 的「Upload command accepts full TargetOptions on all execution paths」。
- [x] 2.25 #594 的小修正：已知結果時不再說「頁面可能已有檔案」，貼上之前頁面離開時則要說；短時限留一半給收尾；沒有人讀 stderr 時剪貼簿仍放回去；拿掉只剩測試在用的 `navigateFileDialog` 與它的腳本。
- [x] 2.26 #596：逾時的訊息說明上層資料夾項目很多時選檔面板可能來不及列完，並給做法。

- [x] 2.27 併入 #597 後的審查（12-31）：編輯選單剛打開時「貼上」還沒準備好，會再看幾次；別的指令遇到留下的選檔面板時，不再建議按「上傳」；驗收腳本說對開不成視窗的原因、開始前看每個視窗的對話框、被中斷時說明剪貼簿沒有放回。

## 3. 實際驗證與交付

- [x] 3.1 完整測試與真的 Safari（2026-12-31，macOS 27.4）：直欄、列表、圖示三種檢視，隱藏且含中文、空白與單引號的檔名，隱藏資料夾，20 MB 的檔，input 與 change、收到後清空、換掉與改網址的頁面，取消與逾時；每一次核對檔名、大小、SHA-256、剪貼簿與自有視窗。貼上那一段改過之後，再上傳四次，都成功。有兩次在選檔之前停下，沒有按任何按鈕：一次是剪貼簿在上傳途中變了，另一次沒有留下訊息。沒有做：System Events 與直接 AX 查詢的耗時比較，以及刻意讓 Safari 失去焦點的案例（只有測試）。
- [x] 3.2 審查與交付：各輪審查的修正都完成，最後一輪（12-31，併入 #597 之後）由一位 Claude 審查者讀程式，沒有別家模型的審查；合併由使用者決定。
