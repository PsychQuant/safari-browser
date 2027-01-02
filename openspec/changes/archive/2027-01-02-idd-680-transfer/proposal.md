## Why

- 大型 JS 回應存入 ResultSlot 時一併回傳長度，省下正常路徑的一趟讀取 (#680)
- save-image --with-cookies 合併完成狀態、錯誤、位元組數和資料長度的查詢 (#684)
- save-image --with-cookies 輪詢應計入 Safari 往返時間，避免逾時後持續等待 (#685)
- save-pdf 與含 Cookie 的影像下載可逐段解碼，降低大型 Base64 回應的記憶體峰值 (#686)
- save-pdf 將完成狀態與已遮蔽的來源資訊一起讀回，少一次頁面查詢 (#687)
- save-image 重新檢視被丟棄的原生目標解析，減少多視窗時的重複列舉 (#695)
- 大型結果最後一段回傳時評估同時清理自有 slot，省去成功路徑一趟 JS (#711)

## What Changes

Check reply boundaries, time budgets and the original tab. Reduce redundant metadata reads, consume Base64 incrementally and never replay an operation after an ambiguous reply.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-transfer` — Large page transfers

## Impact

SafariBridge, ResultSlot, TabPDFReader, SaveImageCommand. Verify with ResultSlot and related fixtures.
