## Why

- upload --js 用 UTF-8 位移切割 Base64，避免逐字素走訪整份檔案 (#681)
- upload --js 評估用 Uint8Array.fromBase64 直接產生檔案位元組 (#682)
- upload --js 把導頁檢查合併進起始與分段回應，減少額外 Safari 往返 (#683)

## What Changes

Keep byte order, file limits, slot isolation and single delivery of input and change. Reduce encoding work and independent address probes.

## Non-Goals

Do not change unrelated commands, weaken checks, or claim a speedup from timing alone.

## Capabilities

### New Capabilities

- `performance-upload` — Bounded file upload

## Impact

UploadCommand, UploadFrame. Verify with Upload and related fixtures.
