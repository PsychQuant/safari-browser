## Why

The specification promised that code which may not have run is never sent in its second form to a page that came in the meantime. The address is checked before that form is sent, in a step of its own, so a page that leaves in between is not seen. The error also said that nothing had been sent again when the second form had been sent.

## What Changes

- The specification says what the check can see. The error no longer says that the code was not sent again.
- The page steps of `screenshot` for a window without an id have a scenario and a test.

## Impact

- Affected specs: document-targeting, screenshot
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
