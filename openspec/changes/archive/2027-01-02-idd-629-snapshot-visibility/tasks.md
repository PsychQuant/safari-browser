## 1. Single visibility check per visited element

- [x] 1.1 Reproduce the old behavior with SnapshotVisibilityTests and confirm the regression assertions fail.
- [x] 1.2 根節點仍檢查一次，其他節點在進入時只判定一次。核對隱藏根、隱藏子樹、文字、JSON 和參照，量測樣式查詢數。 Verify with SnapshotVisibilityTests and the related command tests.
