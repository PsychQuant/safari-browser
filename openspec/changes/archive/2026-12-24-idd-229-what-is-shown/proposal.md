## Why

Three outputs left out what the reader needs or showed what they should not. `save-image` printed the whole address of a resource when a download failed, and the usual failure of a signed address, a 403 after it expired, printed the signature (#229). `pdf-cache get` looked a tab of a named profile up in the default profile's cache without a word (#243). And two runs of `setup --check` could give two answers with nothing to tell them apart (#402).

## What Changes

- The errors of `save-image` shorten the address of a resource; `--show-url` prints it whole.
- `pdf-cache get` warns when the tab's window looks like a named profile's.
- `setup --check` prints the signature of the running code and the processes that started it.

## Impact

- Affected specs: save-image, pdf-cache, blocking-dialog-probe
- Affected code:
  - New: Sources/SafariBrowser/Utilities/ProcessOrigin.swift, Tests/SafariBrowserTests/ProcessOriginTests.swift, Tests/SafariBrowserTests/SaveImageAddressTests.swift
  - Modified: Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/URLText.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/SaveImageCommand.swift, Sources/SafariBrowser/Commands/PDFCacheCommand.swift, Sources/SafariBrowser/Commands/SetupCommand.swift, README.md, CHANGELOG.md
