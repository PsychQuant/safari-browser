## 1. Filter before layout reads

- [x] 1.1 Characterize the old output with SnapshotFilterTests and establish a performance baseline.
- [x] 1.2 提早排除超過深度的節點，達到深度上限即停止追溯父層。每個候選項目至多查一次樣式，不查詢已排除節點的幾何資訊。保留預設、固定定位、隱藏輸入、空間尺寸與參照順序。 Verify with SnapshotFilterTests and the related command tests.
