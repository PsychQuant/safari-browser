## Why

The first review of #495 and #490 found that the error after a press did not help enough. The command it named loads an address without a scheme as a path on the site of the window's first page. It did not say which window is the new one, and three of the four errors said nothing about it.

## What Changes

- Every error after the press says how to find the window and open the page in it, names the windows that were there before, and asks for the address with its `https://`.
- A window that is first seen by a listing that ends too late is named in the error. The page is still not opened in it.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/ProfileWindow.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, CHANGELOG.md
