## 1. Single validation path for simple step fields

- [x] 1.1 Characterize the old output with ScriptInterpreterTests and establish a performance baseline.
- [x] 1.2 只對欄位皆為字串或字串陣列的步驟直接組成既有驗證器所需資料。巢狀條件、對話框及其他類型保留原流程。對照既有 Decodable 的成功結果、錯誤及步驟編號，量測短腳本與 1,000 步腳本。 Verify with ScriptInterpreterTests and the related command tests.

## Measurement

The median of eleven local Debug runs of parseScript with plain wait steps was 18.0 → 6.1 µs for one step and 15.06 → 2.95 ms for 1,000 steps. This excludes process startup and execution. Schema checks also cover unknown keys, invalid types, nested checks and Unicode.
