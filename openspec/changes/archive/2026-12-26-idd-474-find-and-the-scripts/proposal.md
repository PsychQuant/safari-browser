## Why

The last review rounds of several pull requests left small items (#474). Two of them can mislead a person: `find role` with a quote in the value failed with an error that says that the element was found, and a release built into `.build` could be lost while Apple looks at it. The others are sentences and tests that say or hold less than they should.

## What Changes

- `find role` and `find placeholder` compare the value with the attribute; a page that does not answer the search is said.
- The error of `pdf-cache get --file` says how many files the listing shows.
- `scripts/release.sh` refuses a `DIST_DIR` inside `.build` and knows github.com with other capitals or a port.
- `scripts/strict-build.sh` lists a warning in a macro with each place where it is used, and locks a file of its own.
- What `make release-signed` does with a stamp that a killed build left is said as it is.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `find-elements`: a value with a quote, and a page that gives no answer
- `pdf-cache`: how many files the listing shows, and where a secret of an address must not be
- `persistent-daemon`: a stamp that a killed build left

## Impact

- Affected specs: find-elements, pdf-cache, persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/FindCommand.swift, Sources/SafariBrowser/Utilities/PDFCacheFailure.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, Tests/SafariBrowserTests/PDFCacheTests.swift, Tests/SafariBrowserTests/PDFCacheGuidanceTests.swift, scripts/release.sh, scripts/release-test.sh, scripts/strict-build.sh, scripts/strict-build-test.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
