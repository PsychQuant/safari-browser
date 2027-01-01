## Why

啟用 TabPDFWebKitTests 時，manyPages 產生的測試頁面都缺 Resources，qpdf 每頁修補並寫入一則警告，合計 200 則。測試參數以 --warning-exit-0 忽略了所有警告。 (#661)

## What Changes

- 補齊合成頁面的空資源字典並移除忽略警告的選項。確認 qpdf 不再修補，分段、完整檔案與大小斷言都照常通過。不改動產品端 PDF 處理。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `pdf-test-fixtures` — Valid resources for the ranged PDF fixture

## Impact

TabPDFWebKitTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
