## Why

A snapshot sends two representations over the Safari bridge and decodes successful replies twice (#615).

## What Changes

- Send only the selected representation and reuse the decoded reply.

## Non-Goals

Keep the public formats, reference assignment and chunk transport unchanged.

## Capabilities

### Modified Capabilities

- `snapshot` — One representation per snapshot

## Impact

SnapshotPayloadTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
