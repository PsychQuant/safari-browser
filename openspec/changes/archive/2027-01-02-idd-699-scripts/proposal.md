## Why

- ScriptCode.rawReference 避免每次引用都複製後面所有字元 (#699)
- exec 與具名腳本的無變數引數，避免反覆建立 Character 陣列 (#700)
- 具名腳本與 daemon 直接驗證已解碼的 steps，避免把整個陣列寫成 JSON 再讀一次 (#701)
- script run 在同一次執行共用 ScriptSecrets 預處理結果 (#702)
- 具名腳本重用已解析的 if 條件，保留每步動態求值 (#703)
- exec 直接從 StepResult 判斷失敗與 profile 提示，避免解析剛輸出的 JSON (#704)
- daemon exec 共用同次請求已解析的 TargetOptions，避免每步呼叫 ArgumentParser (#705)

## What Changes

Reuse validated inputs only within a run. Preserve substitution, secret masking, conditions, target checks, diagnostics and exit codes.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-scripts` — Script execution

## Impact

ScriptCode, VariableStore, ScriptInterpreter, NamedScript. Verify with Script and related fixtures.
