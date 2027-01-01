## Why

父層走訪已用 isHidden(node) 過濾，接著 walk(node, depth) 又查一次，造成每個可見容器重複呼叫 getComputedStyle。 (#629)

## What Changes

- 根節點仍檢查一次，其他節點在進入時只判定一次。核對隱藏根、隱藏子樹、文字、JSON 和參照，量測樣式查詢數。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### Modified Capabilities

- `snapshot-page` — Single visibility check per visited element

## Impact

SnapshotVisibilityTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
