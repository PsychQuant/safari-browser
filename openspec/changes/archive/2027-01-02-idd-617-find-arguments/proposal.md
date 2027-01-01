## Why

Bad actions can trigger a Safari search before the CLI reports an argument error (#617).

## What Changes

- Resolve the action before any target lookup.

## Non-Goals

Keep the existing click and fill execution checks and locator matching.

## Capabilities

### Modified Capabilities

- `find-elements` — Validate find actions locally

## Impact

FindArgumentTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
