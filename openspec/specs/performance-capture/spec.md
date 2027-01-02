# performance-capture Specification

## Purpose

Window capture readiness with bounded work and stable command behavior.

## Requirements

### Requirement: Window capture readiness

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Bound readiness checks and avoid redundant image encoding where equivalent window-only capture can be demonstrated. Restore the original window and scroll state.

#### Scenario: screenshot --full 依捲動與視窗就緒狀態提早擷取，保留還原與逾時保護 (#679)

- **WHEN** v3.0.0 ScreenshotCommand.swift 的調整大小路徑在 scrollTo 後固定睡 300 ms，設定視窗後再睡 500 ms。#171 的結案紀錄明列這段尚未處理。800 ms 是程式中的等待預算，並非可保證省下的時間。
- **THEN** 用自建靜態、延遲排版、平滑捲動、不可調整與元素裁切頁面，比對像素、尺寸、位置、失敗率及 p50/p95。無法證明就緒時保留保守路徑。

#### Scenario: screenshot --element 與 --content-only 評估先裁切再編碼，避免完整 PNG 落地後重編 (#713)

- **WHEN** 目前 ScreenshotCommand.runCapture 先用 screencapture -l 輸出整個視窗；需要裁切時 ImageCropping.cropPNG 再開檔、解碼並重新編碼。此案是一般與整頁模式共有的影像管線，與 #679 的等待時間分開量。
- **THEN** 驗收需比對比例、像素、透明度、色彩、跨螢幕、全螢幕、Reader 模式及裁切原點。維持目標檢查、失敗清理、無需裁切的行為與 #44、#99、#353 的保護。若原生擷取啟動成本抵銷收益或無法維持相同畫面，保留原方案。

<!-- @trace
source: idd-679-capture
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/ScreenshotCommand.swift
  - Tests/SafariBrowserTests/CaptureReadinessTests.swift
  - Sources/SafariBrowser/Utilities/ImageCropping.swift
-->
