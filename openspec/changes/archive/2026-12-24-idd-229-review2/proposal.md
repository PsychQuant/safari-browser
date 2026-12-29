## Why

The second review of #229, #243 and #402 found two rules that did not hold through a daemon, and a list of processes that can leave out what started the run without saying so.

## What Changes

- A tab without an address is read the same way with and without the daemon.
- A timeout of `--with-cookies` that a daemon reports is `downloadFailed` as well.
- `setup --check` says when a starter that has ended may be missing from its list.

## Impact

- Affected specs: pdf-cache, save-image, blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/ProcessOrigin.swift, Tests/SafariBrowserTests/PDFCacheSafetyTests.swift, Tests/SafariBrowserTests/SaveImageCookieSlotTests.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, Tests/SafariBrowserTests/ProcessOriginTests.swift, CLAUDE.md, CHANGELOG.md
