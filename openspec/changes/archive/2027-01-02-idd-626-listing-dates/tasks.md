## 1. Per-listing date formatting

- [x] 1.1 Measure repeated date construction and characterize the existing output with ListingDateTests.
- [x] 1.2 在每次清單呼叫內重用日期格式器，避免跨請求共享可變狀態。核對時區、缺日期、ISO 8601、列順序與上限，量測合成資料。 Verify with ListingDateTests and the related command tests.

## Measurement

Swift -O, 1,000 dates (epoch + 12,345 seconds per step, UTC+8), alternating seven batches. Median local text formatting took 112.14 ms with a new formatter per date and 0.90 ms with ListingDates. PDF ISO 8601 took 268.66 ms and 1.09 ms respectively. All strings matched. This measures formatting only.
