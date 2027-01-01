## Why

Calling checkValidity() dispatches invalid events during a read and may run application handlers (#616).

## What Changes

- Inspect validation state without dispatching events.

## Non-Goals

Preserve messages, references and output formats.

## Capabilities

### Modified Capabilities

- `snapshot-page` — Passive validation reporting

## Impact

SnapshotValidationTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
