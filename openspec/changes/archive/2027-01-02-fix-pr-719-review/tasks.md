## 1. The wait of `screenshot --full`

- [x] 1.1 Tests for each Example of "Take full page screenshot", seen failing first with two of the conditions taken out
- [x] 1.2 `--full` always resizes and restores the window; only the 300 ms are left out (Take full page screenshot)

## 2. What has no effect

- [x] 2.1 `ImageCropping.writeCrop` and its benchmark are gone, `cropPNG` is as on main
- [x] 2.2 `openspec/specs/performance-capture` is gone (Window capture readiness)
