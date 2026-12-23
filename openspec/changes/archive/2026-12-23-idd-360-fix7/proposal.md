## Why

The review of #360 found that the test of a page in a front window of another Space would not notice a script that sets the tab that is current already, and that two specifications still said something the new behaviour of `open` does not do.

## What Changes

- The test looks at every script that sets a current tab.
- `human-emulation` refers to layer 4 and its exceptions instead of naming only the new tab, and `document-targeting` names `open --replace-tab` as the command that reads the front window once.

## Impact

- Affected specs: human-emulation, document-targeting
- Affected code:
  - Modified: Tests/SafariBrowserTests/OpenNewTabWindowTests.swift
