## Why

The first review of this part of #474 found that the new test of what `pdf-cache get` prints could not pass, because the cache with a record and the one without were one folder. `find role` with an empty value clicked an element with an empty role, which the new text of the specification excludes. The strict build had no requirement at all, so what this branch changed in it stood nowhere, and it counted a warning in a macro twice.

## What Changes

- `find role` with an empty value finds nothing.
- The strict build has a requirement: what it lists, how it counts, and that one runs at a time. It counts a warning in a macro once, and its lock is on the folder of the checkout, so that deleting `.build` does not let a second run in.
- The release script's refusal of an output folder in `.build` is in the specification.
- The tests of `pdf-cache get`, of `find` and of the strict build fail when what they are named for is missing.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `build-and-install`: a requirement for the strict build; the output folder of a release is not in `.build`

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/FindCommand.swift, scripts/strict-build.sh, scripts/strict-build-test.sh, scripts/release-test.sh, Tests/SafariBrowserTests/PDFCacheTests.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
