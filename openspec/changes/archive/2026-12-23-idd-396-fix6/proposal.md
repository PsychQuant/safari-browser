## Why

A timeout of a request to a daemon now counts as one for every command that keeps something in the page. `save-image --with-cookies` is one of them, and its specification still said that its transfer is removed whatever the outcome, which was not so after a timeout of the command's own process before either.

## What Changes

- The specification of `save-image` says what holds after a timeout.
- Tests for it, and for a chunk of `upload --frame` that arrives twice while another is missing.

## Impact

- Affected specs: save-image
- Affected code:
  - Modified: Tests/SafariBrowserTests/SaveImageCookieSlotTests.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, CHANGELOG.md
