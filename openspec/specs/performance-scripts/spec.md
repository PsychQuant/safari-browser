# performance-scripts Specification

## Purpose

Script execution with bounded work and stable command behavior.

## Requirements

### Requirement: Script execution

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Reuse validated inputs only within a run. Preserve substitution, secret masking, conditions, target checks, diagnostics and exit codes.

#### Scenario: ScriptCode.rawReference 避免每次引用都複製後面所有字元 (#699)

- **WHEN** ScriptCode.rawReference 每次碰到 ${raw:name} 都會用一個錢字號加上其後整段 Character 切片組成新陣列，交給 VariableStore.reference。大量引用時累積複製量近似平方成長。
- **THEN** 建議抽出共用的識別字掃描邏輯，從指定索引讀到結尾，避免複製尾端及每次建立前綴陣列。比對完整名稱、位置、跳脫、未封閉、相鄰引用、Unicode 組合字元與錯誤。不可擴充 raw 的適用範圍。

#### Scenario: exec 與具名腳本的無變數引數，避免反覆建立 Character 陣列 (#700)

- **WHEN** VariableStore.substitute、scan、containsReference、part、beginsWithReference 和 ScriptCode.init 對固定文字也會配置整份字元陣列。純文字沒有 ASCII 錢字號時既無變數，也無需處理跳脫的錢字號。
- **THEN** 建議沒有錢字號才提早回傳適當的原文、空集合或 false；有錢字號時沿用完整語法。不能略過引數選項檢查、機密判定、語法驗證或更動錯誤順序。以短字串、長文字、Unicode 名稱、跳脫、原始引用及混合參數做行為和成本比對。

#### Scenario: 具名腳本與 daemon 直接驗證已解碼的 steps，避免把整個陣列寫成 JSON 再讀一次 (#701)

- **WHEN** NamedScript.init 解析外層物件後，會把 steps 再以 JSONSerialization 編碼、轉 String，然後 ScriptInterpreter.parseScript 轉回 Data 再解碼。script list 還會為每個腳本重做。DaemonDispatch.execRunScript 也在已解碼的 steps 上重新編碼後交給 stepsToRun。
- **THEN** 抽出接收已解析陣列的共同入口，仍由同一套 schema 及上限檢查，保留非陣列、缺欄位、錯誤索引、數字與布林、巢狀檢查、重複鍵及其他特殊輸入的既有結果。保留 daemon 的 envelope 驗證和可執行步驟白名單。用 list、show、run、daemon exec 和大量合成檔案量測 CPU、配置與輸出一致性，不能省略驗證。

#### Scenario: script run 在同一次執行共用 ScriptSecrets 預處理結果 (#702)

- **WHEN** NamedScript.check 會以 given 建立 ScriptSecrets，緊接著 ScriptCommand.Run 又用同一份 given 建立一次。初始化包含多輪 JSON、空白折疊、跳脫與排序。同一值有多個相同表示時，去重前還會反覆轉換。whose 也會為每個參數重建物件。
- **THEN** 建議先讓檢查與執行共用單次建立的不可變資料，再量測是否值得提前依 UTF-8 完全一致去重。不可跨呼叫快取、不可在日誌記錄原文，不合併 NFC/NFD 位元組不同的表示。保留檢查與顯示兩套集合、重疊遮蔽、#570、#581 和 #669 的判定。以合成資料比較初始化次數、配置和端到端時間。

#### Scenario: 具名腳本重用已解析的 if 條件，保留每步動態求值 (#703)

- **WHEN** NamedScript.checkReferences、NamedScript.check、ExpressionEvaluator.evaluate 與 ScriptInterpreter.runSteps 都可能解析同一條件。尤其 check 先 parse 取 name 再 evaluate，後者還會 parse。每次會重新做字串正規化及禁用詞檢查。
- **THEN** 只重用同次腳本內不可變的 Condition，變數值仍要在當下讀取。避免提前解析原先不會到達的步驟，保留失敗索引、跳過順序、onError 與動態捕獲結果。以大量條件、相同條件但變數改變、未執行分支及錯誤輸入驗證。先量解析次數及實際時間，不採用跨呼叫快取。

#### Scenario: exec 直接從 StepResult 判斷失敗與 profile 提示，避免解析剛輸出的 JSON (#704)

- **WHEN** 本機 ExecCommand.execute 已有 [StepResult]，卻透過 encodeArray → finish → hasError(in:) 再解析整份 JSON。daemon 回覆沒有指定 profile 時，PreferredProfile.note(afterResults:) 與 hasError 也可能對同一份回覆分別解碼。ScriptCommand.Run 也會解析剛編好的結果來產生提示。
- **THEN** 本機用結構化結果，daemon 的既有文字回覆最多解析一次。保留退出碼、onError: continue、跳過、索引、profile 提示、遮蔽和無效回覆處理；比對 stdout/stderr 及狀態，不能重跑步驟。

#### Scenario: daemon exec 共用同次請求已解析的 TargetOptions，避免每步呼叫 ArgumentParser (#705)

- **WHEN** DaemonDispatch.execRunScript 已解析 targetArgs。InProcessStepDispatcher.runStep 仍對每個步驟呼叫 parseTargetOptions，然後才進入 sharedWindowPin 和 sharedTarget。#170 重用的是分頁解析結果，此處關注純引數解析成本。
- **THEN** 以 1、10、100、1,000 步，分別測試無目標、共用 URL、正規表示式、每步自訂目標。記錄 ArgumentParser 次數、Safari 呼叫數和執行時間。

<!-- @trace
source: idd-699-scripts
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Daemon/DaemonDispatch.swift
  - Sources/SafariBrowser/Scripts/NamedScript.swift
  - Tests/SafariBrowserTests/ScriptWorkTests.swift
  - Sources/SafariBrowser/Exec/ExpressionEvaluator.swift
  - Sources/SafariBrowser/Exec/StepResult.swift
  - Sources/SafariBrowser/Exec/ScriptInterpreter.swift
  - Sources/SafariBrowser/Exec/ScriptCode.swift
  - Sources/SafariBrowser/Exec/VariableStore.swift
  - Sources/SafariBrowser/Scripts/ScriptSecrets.swift
  - Sources/SafariBrowser/Utilities/PreferredProfile.swift
  - Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift
  - Sources/SafariBrowser/Commands/ExecCommand.swift
  - Sources/SafariBrowser/Commands/ScriptCommand.swift
-->
