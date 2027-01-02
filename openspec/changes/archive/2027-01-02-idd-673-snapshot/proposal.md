## Why

- snapshot 只讀一次候選標籤文字，並直接擷取前三個 CSS 類別 (#673)
- snapshot 在支援的 WebKit 使用原生 toWellFormed 處理不完整代理對 (#675)
- 超出單次傳輸容量的 snapshot 直接保留第一次掃描結果，避免整頁重掃 (#694)
- TerminalText.visible 對不需要跳脫的文字直接保留原字串 (#697)
- console 和 errors 支援只取最近 N 則訊息，避免整份緩衝區轉字串回傳 (#710)

## What Changes

Keep references, Unicode, masking and control escapes intact. Reuse the original oversized snapshot and allow selecting recent messages before rendering.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-snapshot` — Snapshot and page log rendering

## Impact

SnapshotCommand, PageLog, TerminalText. Verify with Snapshot and related fixtures.
