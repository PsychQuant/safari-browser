## 目前的決定（2026-12-30，併入 main 之後）

這一節與後面各節不同時，以這一節為準；後面各節是 9 月到 10 月的設計與審查紀錄，保留原文。那時 main 還沒有 #353（視窗以 id 指名）、#494（旗標決定要不要開面板）、#515、#518、#548。

1. **旗標決定，不是權限**（#494）。後面各節說的「有輔助使用權限時預設走原生」「具名例外」都已不成立。
2. **target 的條件是資料，由旗標、字串與解析時讀到的網址組成**，不再帶 regex 選項或 profile。main 的 #353 規則是：`--url`、`--url-exact`、`--url-endswith` 比旗標與網址（`#` 之後可以不同），`--first-match` 與 `--url-regex` 比整個網址，超過 2,000 字元比前 2,000。worker 用 Swift 比，別的步驟用 AppleScript 比，測試把同一組網址交給兩邊，答案要相同。profile 由解析決定視窗；視窗有 id，之後不必再比 profile（9 月審查的 P1）。
3. **檢查都在點欄位之前。** 不通過時沒有開過面板，所以「點擊可能開了面板」那個錯誤階段拿掉了。
4. **沒有 id 就停下。** worker 從頭到尾守著一個視窗，用位置守不住。
5. **路徑用 `realpath`。** 剪貼簿裡的 URL、面板回報的路徑與這裡的字串要相同，`..` 在符號連結之後也照檔案系統走。
6. **成敗只由頁面的憑證決定**（12-30 審查的 P2）。先前面板剛好關閉、焦點或剪貼簿改變、時間到，都會把已送到的檔回報成失敗，使用者就會再傳一次。現在點了欄位之後的錯誤，回報之前先再問頁面約一秒，面板還看得到也繼續問；按下確認之後不再看焦點與剪貼簿；面板有沒有關只決定訊息。下面各節說的「sheet 消失才算成功」不再成立。
7. **取消有自己的事件。** WebKit 對「取消」與「選了欄位已有的那個檔」都送可信的 `cancel`，不必等到逾時。
8. **不用標題認視窗**，除了選單開著、Safari 不回應的那一小段；System Events 的參照也不留著，每次重新取。
9. **父程序結束，worker 立刻結束。** 按了 Ctrl-C 的上傳不可以自己傳完。
10. **最後一次讀選取之後重驗擁有者**（9 月審查的 P1）：先讀完成憑證，還沒交付才做完整的檢查，再按。

已知的限制：選單與按鈕只認英文與繁體中文；其他語言會停下並說找不到什麼。真的 Safari 上的驗收還沒做（工作 3.1）。

## Context

#101 已有 macOS/Safari 27.0 的非 HID 完整上傳實證。既有 nativeUploadEffects 把開啟面板的 JavaScript 與原生流程分開；新的單一腳本須先固定視窗／頁面，再開啟與確認同一個檔案面板。

## Goals / Non-Goals

Goals：取代上傳鍵盤導航，保留 targeting、大檔路徑、具名確認與干擾警告；保存剪貼簿並驗證 input 實際選取結果。
Non-Goals：不修改 PDF 導航、不重寫 JS DataTransfer、不新增平台／語系、不安裝使用者 binary、不自動重試不明結果。

## Decisions

### 有界剪貼簿 lease

新增上傳專用 FileURLClipboard，使用 AppKit 保存全部項目與型別（資料上限 64 MiB），在完整快照與穩定 changeCount 後寫入一個 NSURL。同程序以 pasteboard identity registry、一般剪貼簿跨程序以 Darwin confstr 每使用者私有暫存目錄的非阻塞 advisory lock 拒絕重疊 lease，避免把另一筆暫時內容當成原始快照；所有終態及 init 失敗／解構都釋放鎖。暴露寫入後 changeCount 給腳本檢查。結束時僅在仍為本次 changeCount 時還原；其他內容保留並警告。NSPasteboard 沒有跨程序 CAS，明示最後檢查與寫入間的競爭、SIGKILL／程序崩潰無法保證還原。

### 單一原生腳本

NativeUploadScript.make 接受 selector、absolute path、fileSize、modificationTimeMilliseconds、clipboardChangeCount、window（可選 index）、timeout 與 nonce。target preparation（包含 System Events recovery 與依 stable window ID 切換指定 tab）在排他 lease 內。Swift 在 spawn 前計算 absolute uptime deadline，從原本的程序 timeout 內預留 min(3 秒, timeout/4) 給 best-effort cleanup；外部 watchdog 不延長。腳本先固定 window ID、目前 tab 的頁面 nonce 與 URL，確認沒有既有 sheet；啟動 input 前檢查元素為 file input。所有 AX 動作只指向該視窗的唯一原生 sheet，檢查前景、頁面身分、剪貼簿 changeCount 與單一 deadline。以 AXPress 開啟 Edit 選單、按唯一可用 Paste；選單追蹤期間僅使用 AX owner／title／sheet、clock 與剪貼簿檢查，禁止 Safari AppleEvent／JS；Paste 後對同一選單單次 AXCancel，成功後如仍需檔案確認則恢復完整頁面 owner 檢查；若已交付則轉為快照完成檢查。如 sheet 尚在且無巢狀 sheet，再按唯一可用具名 Upload/Open/上傳/打開/開啟。初始按鈕確認維持 #107 的 stderr trace，不送鍵盤、不碰 default button、不重試。

### 實際選取完成

在固定頁面上保留原 input 的 JavaScript reference，交付前逐次確認仍為同一元素及文件。本次捕捉 input／change 事件作為新選取證據，避免 Cancel＋舊匹配檔案誤判；未觀察新事件的相同檔案重選明確失敗且不清空舊 input。待 sheet 消失後，檢查事件當下 exactly one File 的快照，其 NFC 正規化檔名、size 與 lastModified（毫秒值允許 1 ms 精度差，或恰為朝零截斷到整秒的值；不接受一般 ±1 秒範圍）符合開始時檔案 metadata；交付前頁面／元素改變、事件快照數值不符或截止則失敗；可信交付後的同文件頁面處理依下方 R2 修正。metadata 是結果一致性檢查，並非所有檔案內容的密碼學證明；實測 fixture 另驗證內容。頁面私有 nonce 變數在可安全存取原頁面時清理。

## Implementation Contract

- CLI flags、JS 10 MB 上限與 native routing 保持；--allow-hid 作相容旗標，native 不再控制鍵盤。
- FileURLClipboard 在主執行緒使用，init(fileURL:pasteboard:) 預設 general，可用私人 pasteboard 測試；ownedChangeCount 為 Int；restore() 回傳 restored 或 preservedNewer，還原失敗拋出錯誤。defer／catch 涵蓋 script 錯誤與逾時。
- NativeUploadScript.make 為純 Swift script builder，字串使用既有 escaping 與 selector.resolveRefJS。前景／owner／deadline／clipboard 等拒絕均為明確 AppleScript error，交由既有有界 runner 傳回；沒有 HID fallback。
- performNativeUpload 是可測的實際生命週期：warning → 取得排他 lease／剪貼簿快照 → target preparation → 單一 script → restore。既有 NativeUploadEffects 改由這個流程取代；開啟面板不能留在先前獨立 JavaScript 呼叫。
- stdout 不新增除錯資料。stderr 先警告原生面板、焦點及剪貼簿干擾；具名按鈕 trace 由既有 runner 經控制字元清理後轉送。
- 測試先行：private pasteboard 多型別／錯誤／較新內容測試、script compile 與實際 interpreter 順序／錯誤傳遞、輸入結果判定。完整測試與實際特殊路徑、大檔、拒絕／逾時案例需完成，再進六方 review。

## Risks / Trade-offs

- Paste 有時直接接受、有時需確認 → 觀察同一面板是否仍在，至多一次具名確認。
- 焦點／剪貼簿共享 → 每次動作重新檢查；有不明結果即停，不補按 Return。
- metadata 相同不保證內容相同 → 明示限制，GUI fixture 檢查實際 bytes；本功能仍以使用者指定的 file URL 交給 native chooser。
- 原生對话框仍干擾使用者 → 保留精確 stderr 警告，不宣稱完全無干擾。

## Migration Plan

既有 CLI 參數維持；合併後使用新 native 流程。需要回復時回復本 PR 的 runtime 變更，保留實測紀錄；不在運行時默默切回 HID。

## Open Questions

無待使用者裁決事項；實作中若 metadata 或 Safari 操作觀察與設計不同，以新的實測修正 artifact 並記錄。

正常輪詢到期會先進腳本錯誤清理；清理 AppleEvents 各使用 1 秒上限。Stalled IPC、SIGKILL 或清理期間失去 owner 仍不能保證選單／頁面狀態被移除，這時不重送操作，需使用者檢查殘留面板。

本機公開 WKUIDelegate 無視窗測試提供真實 File：原樣本 1789595607627 ms 被回報為 1789595607000 ms；正負時間及秒邊界均呈現朝零截斷。NativeUploadWebKitTests 直接將真實 File 交給正式 validator，補足假 DOM 模型的缺口；此測試不涵蓋 Safari AX／選單整段流程。

## R2 審查修正

- 以 window capture listener 在一般 input／change handler 前保存第一次可信事件的檔案 metadata；事件當下仍檢查原文件、URL、selector、input 身分與模式。先前守衛維持於所有會再送檔案的 AX 動作；sheet 關閉後只讀取快照並檢查原視窗／分頁與文件 nonce，不再要求已消耗的 input 留在 DOM 或同文件 URL 不變。完整換頁仍因原文件證據消失而無法確認，不自動重試。
- 初始化及每次交付前 owner 檢查都拒絕 webkitdirectory；multiple 保留，仍只交付一個指定 regular file。這項拒絕不代表普通面板的非同步 Paste 時序已完成 GUI 驗收。
- 毫秒換算朝零取整，使負時間小數毫秒不先跨到前一個整秒；精確毫秒誤差仍限 1 ms，整秒表示仍要求完全相等。
- 無視窗 WebKit 回歸測試實際包含同步清空 input、替換 input、更新 URL 與負時間邊界。這些測試不操作 Safari、AX 或 Print。

## R3 事件順序與關閉等待

先監聽可信 input，再以 change 作為相同 listener 的第二個入口，兩者共用第一次交付快照。Paste 後先讀完成結果；若已交付，即使 sheet 尚在也不再按 Upload。確認後的等待只有視窗／分頁、前景、原面板單一／無巢狀檢查，不重新要求 input／URL 維持交付前狀態。普通面板的選取就緒證據仍需 GUI 實測，不能把固定延遲或事後檢查當成事前證明。

## #169 確認前選取證據

### 有界原生選取讀取器

NativeUploadSelectionProbe.check(windowID: Int, expectedPath: String, deadlineUptime: Double) -> String 回傳 MATCH 或明確非成功狀態。C AX 僅執行讀取，不含 AXPress。透過 BoundedAXWorker 每次最多 0.8 秒、每次 IPC 不超過剩餘額度，最多 256 節點、18 層、32 視窗及每個結構陣列最多 64 個元素；AXCopyAttributeValues 的 count 查詢必須先限額，避免一次配置無界 children。明確驗 Safari 前景、CGWindowID、唯一 open-panel；搜尋只沿有限結構節點，不展開 AXWebArea、sidebar 或未選取 rows。ColumnView 經 columns／contents／selectedChildren；ListView 經 selectedRows；IconView 經 selectedChildren。葉節點必須帶 AXSelected=true 及 file-reference/path URL；file-reference 以 NSURL.filePathURL 解析。每個檢视群組先核對選取數量；祖先資料夾不是最終選取，多個選取或多個候選檔案一律拒絕。結果要與 canonical absolute regular-file path 完全一致；必要的檔案系統查詢留在唯讀 worker、受外部程序 watchdog 約束。測試使用 provider adapter 重現三種模式與大小／深度／時間／歧義邊界。

### 固定請求的內部上傳 worker

NativeUploadRequest 為 Codable/Sendable，欄位為 version=1、selector、path、fileSize、modificationTimeMilliseconds、clipboardChangeCount、window、timeout、nonce、windowID、tabIndex、deadlineUptime；含 parent image UUID 的隱藏 __native-upload 入口只接受一筆至多 128 KiB 的 base64 JSON。驗 schema、合理長度／範圍、穩定 windowID/tabIndex、剩餘 deadline、實際父程序 proc_pidpath 與自身 executable 相同、parent image UUID 等於目前載入 image，才接觸剪貼簿或 UI。固定 builder 於 child 主執行緒產生腳本；絕不接受任意 AppleScript source。橋接 class SBNativeUploadBridge 使用 TaskLocal request context；selectionForWindow: 只允許 request 綁定視窗和路徑。logger 明確寫 stderr 以保留既有確認公告。worker 不取得第二份 clipboard lease；parent 持有原 lease 至 child 結束。直接 shell 呼叫或不符身分的 child 在 UI 前失敗。版本 guard 不是 macOS 權限替代品，父程序路徑 guard 也不宣稱防禦惡意同使用者程序。

### 原生證據與確認整合

保留 performNativeUpload 的生命週期，以 NativeUploadRequest 傳遞固定參數。NativeUploadScript.make 的正式 builder 在具名確認前呼叫 SBNativeUploadBridge，非 MATCH 一律不確認；有限輪詢只重讀，不重送 Paste。每轮先讀交付狀態，已交付直接進唯讀完成階段。原有 verifyUploadPanel 在 probe 前後保留，最後 native MATCH 後立即作 clock／clipboard 檢查再 AXPress，盡量縮短非原子間隔。控制流程 adapter 測試明確證明未知／歧義／剪貼簿變更／已交付不送確認。父程序沿用 runShell 逾時與 MCP owned group，child trace 用 #167 schema 驗證後合併，診斷不包含重複 trace；元素不存在及 timeout 維持既有對外錯誤。

實測證據：ColumnView 82 節點、ListView 35 節點、IconView 28 節點均讀出自有隱藏 Unicode／空白／單引號路徑。先切模式後 Paste 的列表／圖像探測 files count=0，偏好、剪貼簿及視窗清理完成。這只證明讀取拓樸，完整上傳與效能驗收仍是 3.1／3.2 的未完成工作。

## R4 頁內完成狀態完整性

### 私有完成憑證

R1 review 的可重現缺陷：可探索的 window state 暴露 selection 與 listener，頁面可直接修改、整個替換或以偽造 isTrusted 物件呼叫 listener；若面板隨後取消，CLI 可誤判成功。使用另一個 UUID receiptToken（與可探索 key nonce 不同），僅在初始化 IIFE 的私有變數中保存；listener、snapshot、預期 metadata 及驗證全部放入閉包。外露的凍結 read() 只在可信 input/change 與預期 metadata 完全吻合後回傳 token，函式本體只引用私有變數，不能透過 toString 取得 token literal。完成查詢腳本只呼叫 read()，絕不再次把 token 傳入頁面；AppleScript 保留 token 並以完整相等轉為 OK，裸 OK 或假 receipt 拒絕。初始化捕捉事件方法、原生 input.files／File／Blob getters 與會用到的內建函式，防止初始化後改寫產生假資料。state global 仍可刪除，cleanup 透過閉包 dispose 移除 listener 並釋放本次狀態，不留下每次上傳的永久 property。

此保證是初始化後的狀態完整性；Safari do JavaScript 在頁面 realm 執行，預先遭改寫的原生方法或 DOM 仍不是可信隔離環境。本設計不宣稱對任意敵意頁面提供 browser isolated-world 保證；原生 AX 仍獨立限制確認的檔案路徑。

### 自有負向與效能驗證

同一 localhost fixture 驗取消、截止、未知選取不送確認，並核對自有視窗清理／clipboard；比較受限 System Events 選取查詢與直接 AX 的完整路徑結果及耗時，不將 timeout 算成功或將無檢查舊流程當等效基準。完整上傳的四筆 R1 實測為 13.204–13.749 秒；每次兩筆 AX wait 合計約 75–103 ms，尚未宣稱整體加速。

正常 dispose 會清除自己的計時器、移除 listener 並刪除 global；若 global 被頁面整個替換，原閉包另以初始化時捕捉的 setTimeout/clearTimeout 安排 timeout+3 秒的 dispose 後盾。瀏覽器背景節流或頁面自行取消計時器不在硬截止保證內；這項 best-effort cleanup 不派送任何原生 UI 動作。

## R2 review 的觀察契約校正

真實 WebKit 重現：delegate 交付 13-byte file，較早註冊的 window capture listener 使用真正 DataTransfer 將 input.files 改成 14-byte file，原生 getters 觀察到 14 bytes，receipt 回傳成功。原先新增的「wrong trusted file 一定不釋出 receipt」措辭過度承諾；這不是 getter 被覆寫，而是合法 DOM setter 改了真正 FileList。

裁定：receipt 保證私有 observer 結果，拒絕無可信事件時直接修改 state/global/listener 製造的假成功；它不是瀏覽器不可變的交付紀錄或內容雜湊證明。原生 AX 的確認前路徑授權維持，不採 page receipt 授權新的確認。這次不引入瀏覽器 extension／isolated world。保留原始拒絕假設的 RED 紀錄，將 repository 測試命名為 testReceiptObservesFileListAfterEarlierCaptureListener，明確記錄已知限制；不得把該測試列為「敵意頁面錯檔攻擊已修復」。既有真正錯誤 metadata、property override 與無可信事件的 state 偽造拒絕測試均維持。

R2 另項裁定：真實 /tmp、/private/tmp、/var/tmp、/private/var/tmp、系統暫存與 realpath 六種入口，parent request.path、probe canonical helper 與 CF file-reference 的 Foundation 字串全部一致，且獨立 Darwin realpath 指向正確檔案；實體檔改成 symlink 仍拒絕。所稱 /private 必然不一致被實測反駁，runtime 不為此變更。確認公告改回傳 Bool；deadline、clipboard、標題或寫入失敗一律 false，AppleScript 只有 true 才 AXPress，標題比對考慮 case/diacriticals。負向 harness 同時拒絕程序 capture 截斷及 TerminalText 的 …[truncated]，零公告才有可用的零確認證據；已有公告不代表一定派送，仍是保守失敗。

## #179 解析至捕捉間的原條件

### 封閉原生 target constraint

NativeUploadTargetConstraint 為 Codable/Sendable/Equatable 的 immutable value。`from(_ target: SafariBridge.TargetDocument) throws -> NativeUploadTargetConstraint?` 對 urlMatch 保留 matcher；對 resolvedTab 保留 optional matcher 與 profile；其他 positional case 返回 nil。matcher 有 contains/exact/endsWith/regex 四種 kind、pattern（UTF-8 <=65536、不得 NUL）與 regex options；profile 若存在須非空、UTF-8 <=4096、不得 NUL。JSON 為 optional matcher {kind,pattern,options（regex 必填）} 與 optional profile，至少一個；未知 keys／null／非法 kind、欄位組合或 regex option bits 拒絕。Regex 在 construction/decode 編譯一次，matches(url:windowName:) 沿用 UrlMatcher.matches 與 parseProfile。不能接受任意 AppleScript／JS。

### 捕捉前原條件守衛

UploadCommand 在仍持有 scoped TargetDocument 時建立 constraint，傳給 performNativeUpload 和 NativeUploadRequest 的 optional targetConstraint。Worker validation 在任何 UI 前驗解碼；`makeScript()` 只傳 `targetCheckRequired` 給固定 builder。新 @objc targetMatchesWindow:urlString:windowName: 使用 TaskLocal request，綁 windowID、deadline 與 clipboard 前後檢查並比對 constraint。腳本先取得 candidate URL／Safari window name，要求 bridge true，才將該候選視為 owner 並繼續 activate／initializer／input。後續原 URL/document/input 守衛維持；不符合時直接失敗，不 rematch／re-resolve／重送。無 constraint 不加新的 Safari 查詢，保留 positional targeting 行為。

這項補強不提供穩定 tab ID；同 URL 的頁面替換仍依既有語意在 worker 初始化後綁 document/input。Profile 沿用現有 window-name parsing，不宣稱不同的原生 profile 身分來源。

## #171 有界選取就緒

### 可辨識的 pending 選取

NativeUploadSelectionProbe 的字串結果新增 PENDING；完整觀察指既有有界結構與必要選取屬性，不展開未選取 rows 或網頁內容。只有支援且完整可讀的原生檢視，至少成功查詢一個 selected-rows／selected-children 集合，而且所有此類集合均為空時才回傳。必須完成原本的前景／windowID／唯一面板及 deadline 重驗。ColumnView 沒有任何可查詢選取集合、已選群組缺少可信葉節點、讀取失敗、錯檔、歧義及超界仍為 UNAVAILABLE；不將不確定性重新命名為 pending。Worker callback 的 request／clipboard／deadline 前後檢查保留，無效 context 不得回 pending。

### 貼上後立即觀察與有界重查

移除 NativeUploadScript 貼上後固定100 ms，使用同一腳本內的等待分支：先 verifyUploadCompletionTarget，再讀本次 receipt。OK 轉現有只讀完成；非 OK/PENDING 立即失敗。receipt PENDING 且面板仍在時，完整 verifyUploadPanel 包住原生選取讀取；MATCH 前進、PENDING 等待、其他結果立即拒絕。面板已消失但 receipt 仍 PENDING 時僅等本次完成證據，不再次開面板。每次等待為 min(0.1秒, uploadEndTime - systemUptime)，等待前後檢查原 monotonic deadline；不建立新的期限，不重送 Paste／AXCancel／確認。

立即 MATCH 路徑用這次讀取取代原本確認區塊的第一次 selection 檢查，不能多加一次完整 AX traversal。原本確認前的第二次選取、頁面／視窗／前景、剪貼簿、deadline 與確認公告授權保留；任何一次失敗都不按鈕。新的等待不把 AX acknowledgement、sheet 存在、PENDING 或私有 receipt 本身當成新的原生確認授權。已觀察 OK 後只走既有完成階段，仍要面板關閉。

### 同 fixture 的等待證據

先用真實 selection provider 邊界的空集合／故障矩陣及真正產生的 AppleScript 控制流程 adapter 做行為 RED/GREEN。adapter 僅替換外部 UI 讀取、時鐘與等待，不替換 production 分支；記錄每次等待、觀察、guard 與確認計數，涵蓋立即 MATCH／已交付、延遲 PENDING、永遠 PENDING、UNAVAILABLE、取消／前景／owner／clipboard 變化及截止前後。基準比較同一 fixture 的等待成本與成功率，立即就緒不得付固定100 ms或新增選取 traversal。實際 Safari 三種檢視／特殊檔名／大檔與延遲就緒仍屬3.1；無 GUI 證據不宣稱原生加速或完成驗收。

### 內部 worker 的 pacing 所有權

整合 #184 的共用 CLI 邊界時，NativeUploadWorkerCommand 必須以明確型別列為內部 worker；外層 upload 才擁有一次 pacing。不能因為 helper 另起程序而在 child 與 parent 各等一次，也不能改成所有 hidden command 都豁免。以 malformed request 在任何剪貼簿或 UI 前拒絕的正式 worker 路徑驗證：有效 pacing 下 child sleep 計數為0，無效 pacing 也不得蓋過 worker 自己的 request 診斷。公開 upload 與其餘命令沿用現有共用邊界。

## R3 審查後的邊界修正

### 原始條件與單次原生解析

**Supersedes**: native-upload-file-url / 封閉原生 target constraint

先前 `from(scoped)` 在 window-only profile 的條件被轉成位置後才讀取，已無法保留原意。UploadCommand.resolveNativeRequestTarget() 回傳 `(resolved: ResolvedWindowTarget, constraint: NativeUploadTargetConstraint?)`，是正式命令呼叫、任何 UI／剪貼簿動作之前的唯讀邊界。從 TargetOptions.resolve() 與 resolveProfile() 取得原始值，沿既有空 profile 處理，呼叫 `from(original, profile:)`，然後只做一次 `resolveNativeTarget(from: original, profile:)`。保留首次結果的 stable window ID；不得再 collapse 成 z-order 位置重讀。原生流程取得不到 stable ID 仍在檔案動作前拒絕。

Factory 對原始 positional target 也能攜帶明確 profile；resolvedTab 的 carried profile 保留，若另給的 profile 衝突則拒絕。URL matcher 語意、profile window-name parsing 與封閉 JSON schema 不變。真正無 URL／profile 條件時仍返回 nil。測試必須由解析後的 UploadCommand 呼叫正式準備方法，包含 profile-only、profile＋window、四種 URL matcher、document／window-tab、歧義拒絕、無條件位置及固定 request round-trip；兩次位置觀察間 Work42／Personal41 換位的 fixture 必須仍得到42與Work條件。

### 最終選取後的 owner 與交付重驗

**Supersedes**: native-upload-file-url / 原生證據與確認整合

原程式把兩次完整 verifyUploadPanel 都放在最後一次 readUploadSelection 之前，讀取途中 owner 改變沒有完整重驗。保留讀取前一次 guard；讀取後先用 verifyUploadCompletionTarget 確認視窗／分頁／前景與 lease／deadline，再重讀本次 receipt。OK 只走既有只讀完成，容許交付後 input 被消耗或同文件 URL 改變；非 OK/PENDING 立即失敗。只有 PENDING 才作讀取後的完整 verifyUploadPanel，再檢查截止／剪貼簿、確認公告 Bool 與 AXPress。最後原生 selection 的讀取次數仍為2；新增的 completion query 是正確性成本，不能把移除100 ms直接當成端到端加速。

Adapter 在第二次 native read 中改變 tab、URL、input、front window 必須零確認；同期間已交付並消耗 input／改同文件 URL 時，不可再確認，也不可誤要求交付前 input 仍在。晚到錯誤 metadata 應失敗。它仍不保證最後 guard 與 OS 動作原子化，亦不把 confirmation counter 當成真實檔案交付。

R3 補充：最後一次原生選取觀察可在已交付後變成 PENDING／UNAVAILABLE。先保存其結果並檢查 completion ownership；明確 OWNER_CHANGED／DEADLINE／CLIPBOARD_CHANGED 或未知協定狀態仍立即失敗。對正常 MATCH／PENDING／UNAVAILABLE 再讀 receipt；有效已交付只轉只讀完成，不借它授權任何確認。receipt 仍 pending 時，最後選取非 MATCH 立即失敗，不重啟等待。這不改 readiness 階段的未知立即拒絕，也不把未知變成 pending。
