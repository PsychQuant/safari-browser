## 1. Subprocess output suffix handling

- [x] 1.1 Characterize the old behavior with ProcessOutputEndingTests and measure the full-response scan.
- [x] 1.2 為常見結尾使用尾端判斷，保留 CRLF、連續換行、其他 Unicode 行分隔與無效 UTF-8 的既有結果。以舊正規表示式逐位元組對照並量測。 Verify with ProcessOutputEndingTests and the related command tests.
