## Why

HistoryCommand、DownloadsCommand 和 PDFCacheFormat 會在清單中為每筆日期重新建立相同設定的格式器。PDF 的 ISO 8601 輸出也有相同成本。 (#626)

## What Changes

- 在每次清單呼叫內重用日期格式器，避免跨請求共享可變狀態。核對時區、缺日期、ISO 8601、列順序與上限，量測合成資料。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `listing-dates` — Per-listing date formatting

## Impact

ListingDateTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
