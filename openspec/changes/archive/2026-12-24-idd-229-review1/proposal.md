## Why

The first review of #229, #243 and #402 found two ways in which the whole address of a resource still came into an error: a script of `save-image --with-cookies` that ran out of time, and a network error that is not a `URLError`. The warning about a named profile looked the window up a second time and could be about another window.

## What Changes

- Both errors are `downloadFailed` with the shortened address. An unsupported scheme also names `--show-url`.
- `pdf-cache get` reads the address and the name of its window in one script.

## Impact

- Affected specs: save-image, pdf-cache, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/SaveImageCommand.swift, Sources/SafariBrowser/Commands/PDFCacheCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/ProcessOrigin.swift, Tests/SafariBrowserTests/SaveImageAddressTests.swift, Tests/SafariBrowserTests/SaveImageCookieSlotTests.swift, Tests/SafariBrowserTests/PDFCacheSafetyTests.swift, Tests/SafariBrowserTests/PDFCacheTests.swift, Tests/SafariBrowserTests/ProcessOriginTests.swift, CLAUDE.md, CHANGELOG.md
