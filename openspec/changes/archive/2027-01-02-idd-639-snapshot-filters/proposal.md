## Why

一般互動快照會在 --depth 過濾前讀取 offsetParent、樣式和矩形。--compact 即使 display:none 仍先求矩形，部分節點同時重複查詢樣式。 (#639)

## What Changes

- 提早排除超過深度的節點，達到深度上限即停止追溯父層。每個候選項目至多查一次樣式，不查詢已排除節點的幾何資訊。保留預設、固定定位、隱藏輸入、空間尺寸與參照順序。

## Non-Goals

Keep the CLI, error handling and output formats unchanged.

## Capabilities

### New Capabilities

- `snapshot-filtering` — Filter before layout reads

## Impact

SnapshotFilterTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
