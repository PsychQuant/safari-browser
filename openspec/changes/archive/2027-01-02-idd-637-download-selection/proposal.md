## Why

DownloadsCommand 在排序與套用 limit 前，對每個有效項目都建立檔名、網址和 DownloadEntry。預設只需要 50 筆，許多路徑運算的結果隨即被丟棄。 (#637)

## What Changes

- 保留逐筆欄位驗證及完整診斷，排序後只對入選的資料取檔名與網址。量測小清單與大量項目，核對日期相同、缺日期、無效項目、順序及 limit。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `download-selection` — Deferred download presentation

## Impact

DownloadSelectionTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
