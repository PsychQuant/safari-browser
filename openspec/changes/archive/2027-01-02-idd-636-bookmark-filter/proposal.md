## Why

BookmarksCommand.filtered 在沒有條件時仍以 filter 建立新陣列，指定資料夾與文字搜尋時也會處理所有不相符的標題及網址。 (#636)

## What Changes

- 無條件直接回傳原有資料，先排除資料夾不符的書籤，再檢查標題和網址。核對空字串、大小寫、Unicode、順序與重複項目並量測。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `bookmark-filtering` — Avoid redundant bookmark filtering

## Impact

BookmarkFilteringTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
