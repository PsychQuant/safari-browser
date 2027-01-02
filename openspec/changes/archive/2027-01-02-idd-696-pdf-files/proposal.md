## Why

- pdf-cache 讀取 WebKit 紀錄時只解析一次共用檔頭 (#696)
- save-pdf 從記憶體寫入驗證用暫存檔，減少一份完整 PDF 的落地與回讀 (#712)

## What Changes

Read each record header once and publish memory-backed PDF data through the restricted destination stage with all existing checks.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-pdf-files` — Verified PDF publication

## Impact

WebKitCacheReader, PDFCacheOutput. Verify with PDFCache and related fixtures.
