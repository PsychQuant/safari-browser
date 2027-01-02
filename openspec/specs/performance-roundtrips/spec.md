# performance-roundtrips Specification

## Purpose

Page reads and actions with bounded work and stable command behavior.

## Requirements

### Requirement: Page reads and actions

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Preserve target identity, event ordering, visibility diagnostics and deadlines while lowering page calls. URL-only polling may opt into a shorter interval. Benchmarks must keep payloads private.

#### Scenario: 評估讓 wait --for-url 自選較短的檢查間隔，保留 500 ms 預設值 (#674)

- **WHEN** WaitCommand.pollUntilDeadline 在未命中時最多睡 500 ms。快速導頁若剛好錯過第一次檢查，可能多等近半秒。建議先用本機固定頁面比較預設與自選的 100、200 ms 間隔，記錄偵測延遲、Apple event 次數及負載。尚未實測端到端改善。
- **THEN** 維持預設 500 ms、目標分頁識別、逾時界線、取消與對話框檢查。先限定 URL 這種只讀條件，避免提高任意 JS 的執行頻率。只有在成功率與目標正確性不下降、額外負載可接受時採用。

#### Scenario: 建立 CLI 到 Safari 的往返基準，區分程序啟動、AppleScript 與網頁執行成本 (#676)

- **WHEN** v3.0.0 的 scripts/benchmark-performance.py 已有離線情境及選用的本機網頁測試，網頁情境目前集中在 get title、get url、js title。尚無法量出 find、空內容、分段讀取實際少一次往返能省多少。離線 wait 0 不足以推算。
- **THEN** 輸出中位數、p95、樣本數、失敗率與呼叫次數。確認結果、命中分頁、事件順序和動作次數不變。禁止把 URL、頁面文字、填入值或原始腳本寫入報告。真實耗時不作易受負載影響的 CI 門檻，以確定性的呼叫次數和行為做回歸測試。

#### Scenario: get text 與 get html 以單次回應區分真正空值和傳輸失敗 (#677)

- **WHEN** v3.0.0 的 GetCommand.swift 對帶選擇器的 get text 和 get html，第一趟若回來空字串就再送 JS 查長度。真正空值也要第二趟，且兩趟間 DOM 可能改變。Utilities/PageAnswer.swift 的 value 也有相近判斷，可一併評估共用。
- **THEN** 回應被截斷、無回應、元素消失或分頁已換時不得誤報成功。保留分段讀取時的分頁鎖定與結果清理，涵蓋 #220、#231、#272。

#### Scenario: 減少 find 點擊與填寫的 Safari 往返，保留分頁鎖定與動作只執行一次的保證 (#678)

- **WHEN** v3.0.0 的 FindCommand.swift 中，正常命中的 click 分搜尋、遮擋檢查、點擊三次頁面 JS；fill 分搜尋、填值兩次。ResolvedReadGuardTests.testFindActsOnlyOnTheElementItFound 也明列 3 和 2。這是頁面呼叫數，尚未量測端到端時間。
- **THEN** 保留 profile、--first-match 警告、動作前保護與錯誤分類。點擊至多一次，input、change 依原順序各一次，未命中不得觸發。保留 #8、#233、#569、#617 的行為。若無法維持同等正確性，保留原路徑。

#### Scenario: get count 評估把可見性和數量放在同一次頁面讀取 (#709)

- **WHEN** GetCount.read 強制 asksApartOnly，以額外的 askApart 讀可見性。原因是數字經 AppleScript 的顯示方式和文字不同，也必須避免把其他頁面的狀態套過來。這是已知限制，不能直接刪除第二趟。
- **THEN** 核對 stateless 和 daemon 各自的數值表示（含 1.0）、無效選擇器、頁面更換、背景警告、時間上限、回應丟失和原有隱私規則。不得為取得狀態延誤或丟掉已取得的計數。先補 page-visibility 規格與回歸案例，再依 #676 實測。

<!-- @trace
source: idd-676-roundtrips
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/WaitCommandRoundTripTests.swift
  - Sources/SafariBrowser/Commands/WaitCommand.swift
  - Sources/SafariBrowser/Commands/FindCommand.swift
  - Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
  - docs/roundtrip-benchmark.md
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Tests/SafariBrowserTests/PageRoundTripTests.swift
  - scripts/benchmark-roundtrips.swift
  - Tests/SafariBrowserTests/SilentPageTests.swift
  - Tests/SafariBrowserTests/WindowPinFakeSafari.swift
  - Tests/SafariBrowserTests/WindowPinCommandTests.swift
-->
