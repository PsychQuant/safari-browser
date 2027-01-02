# performance-transfer Specification

## Purpose

Large page transfers with bounded work and stable command behavior.

## Requirements

### Requirement: Large page transfers

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Check reply boundaries, time budgets and the original tab. Reduce redundant metadata reads, consume Base64 incrementally and never replay an operation after an ambiguous reply.

#### Scenario: 大型 JS 回應存入 ResultSlot 時一併回傳長度，省下正常路徑的一趟讀取 (#680)

- **WHEN** SafariBridge.doJavaScriptLarge 先送 slot.storeScript，再送 slot.lengthScript。ResultSlot.storeScript 已算出 s.len，卻只回傳空字串。此案處理已進入分段傳輸後的往返，與 #677 的選擇器空值不同。
- **THEN** 依 #676 量測 0、1、多段、跨 UTF-16 邊界、分頁切換和舊 daemon。核對輸出位元組、執行次數、清理與錯誤分類。

#### Scenario: save-image --with-cookies 合併完成狀態、錯誤、位元組數和資料長度的查詢 (#684)

- **WHEN** SafariBridge.fetchResourceWithCookies 在 doneJS 回報完成後，成功時分別執行 errorJS、actualBytesJS、slot.lengthScript。三者都來自同一個 slot。與 #680 不同，這是非同步影像下載。
- **THEN** 以 FakePage 計數，測試成功、錯誤、遺失 slot、空回覆、同時兩次下載及大檔，再依 #676 量測端到端時間。

#### Scenario: save-image --with-cookies 輪詢應計入 Safari 往返時間，避免逾時後持續等待 (#685)

- **WHEN** SafariBridge.fetchResourceWithCookies 以 timeoutSeconds × 10 限制輪數，每次另睡 100 ms。預設 30 秒等於 300 輪。若每次查詢耗時 100 ms，全部未完成時光輪詢約 60 秒，還不含其他階段。這是模型估算。
- **THEN** 另記錄正常路徑與逾時路徑的實際總時間及輪數。

#### Scenario: save-pdf 與含 Cookie 的影像下載可逐段解碼，降低大型 Base64 回應的記憶體峰值 (#686)

- **WHEN** TabPDFReader.read 先用 readResultSlot 串回整份 Base64 String，再建立完整 Data。影像的 fetchResourceWithCookies 還會從 data URL 複製 payload。50 MiB 資料約需 66.7 MiB Base64 文字。這是表示大小，非實測常駐記憶體。
- **THEN** 比對輸出逐位元組一致、清理、呼叫次數、峰值 RSS 及 p50/p95。若小檔退步須保留簡單路徑。

#### Scenario: save-pdf 將完成狀態與已遮蔽的來源資訊一起讀回，少一次頁面查詢 (#687)

- **WHEN** TabPDFReader.awaitCompletion 已從 slot 讀到完成狀態、位元組數、長度與 service worker 判定。成功後 read 又呼叫 shownScript 取同一 slot 已保存的 s.shown。這一趟和資料大小無關，對小 PDF 特別值得評估。
- **THEN** 逐案驗證缺失或惡意欄位、超長路徑、導頁、控制狀態、失敗原因、逾時與取消。比對相同檔案、輸出與提示，重跑 TabPDFReaderTests 及本機 WebKit。

#### Scenario: save-image 重新檢視被丟棄的原生目標解析，減少多視窗時的重複列舉 (#695)

- **WHEN** SaveImageCommand.run 依序 resolveFirstMatchOnce、丟棄 resolveNativeTarget 的回傳值，再 resolveElementResource。對 resolvedTab、windowID 等目標，原生解析可能走 listAllWindows。必須區分原生視窗驗證、分頁定位與必要的重驗，不能直接刪除防護。
- **THEN** 先在 1、40、200 個分頁及不同目標旗標下用測試替身計數，再評估同一命令內傳遞已驗證的位置或縮小第二次查詢範圍。驗收要求正常命中少一次額外目標查詢或全視窗列舉，錯誤時保留背景分頁、對話框、profile、--first-match 和切頁的拒絕條件。含 Cookie 的讀取與下載必須在同一正確分頁，不能因加速而改用另一同網址分頁。

#### Scenario: 大型結果最後一段回傳時評估同時清理自有 slot，省去成功路徑一趟 JS (#711)

- **WHEN** SafariBridge.readResultSlot 成功後由呼叫方另送 removeResultSlot。#680 是寫入時帶回長度；這裡只研究讀完後的清理。先限 doJavaScriptLarge 自己建立、後續無須讀取 progress 或 error 的 slot，呼叫者擁有的 slot 不改。
- **THEN** 先用 fake 覆蓋單段、多段、尾端代理對、並行、取消、逾時、最後回覆截斷與頁面更換。驗收不得刪到其他呼叫、不得把缺段當成功、不得重播原運算式，不增加異常時限。僅在成功路徑實測少一趟且原錯誤分類都保留時採用。

<!-- @trace
source: idd-680-transfer
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/ResultSlotGoneTests.swift
  - Sources/SafariBrowser/Utilities/Base64Transfer.swift
  - Tests/SafariBrowserTests/PageTextInErrorsTests.swift
  - Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
  - Sources/SafariBrowser/Commands/SaveImageCommand.swift
  - Tests/SafariBrowserTests/TransferBudgetTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/SaveImageCookieSlotTests.swift
  - Sources/SafariBrowser/ResultSlot.swift
  - Sources/SafariBrowser/Utilities/CookieFetch.swift
  - Tests/SafariBrowserTests/TabPDFReaderTests.swift
  - Sources/SafariBrowser/Utilities/TabPDFReader.swift
-->
