## Why

`open --new-window --profile P --allow-hid` gave up when the window it had just opened disturbed the listing of the windows, left that window empty, and told the user to run it again. Two tests that came with main do not know the question about the visibility.

## What Changes

- A listing that the change of the windows spoiled is taken again. Another failure after the press says that the menu was pressed.
- A new window whose id cannot be read has a message of its own.
- The address is given to the window, not to the page it starts with.
- The session is looked at once more just before the press.
- The specification names three limits that it did not.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/ProfileWindow.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, Tests/SafariBrowserTests/BackgroundTabBridgeTests.swift, README.md, CHANGELOG.md
