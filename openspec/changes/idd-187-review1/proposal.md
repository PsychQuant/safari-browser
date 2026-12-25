## Why

The first review of #187 found that the deeper look could miss a dialog that was found before: a side bar with many rows comes before the page in the tree, and reading it to its last level used up the 128 nodes, or the 95 ms, before the walk came to a dialog at level 3.

## What Changes

- The window and the five levels below it are looked at before anything further down, and what is further down takes no nodes from them. So each dialog that a look at five levels finds is still found.
- The specification says when a window without a dialog still gives the warning: more than 128 nodes, more than eight levels, or a read that was not answered in time.
- The tests make the probe with the limits of the product, not with limits of their own that happen to be the same.
- The requirement about the chrome no longer points to pull request #200.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `blocking-dialog-probe`: the order in which the levels are looked at, and when a window without a dialog is not clear

## Impact

- Affected specs: blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/BoundedDialogProbe.swift, Tests/SafariBrowserTests/BoundedDialogProbeTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
