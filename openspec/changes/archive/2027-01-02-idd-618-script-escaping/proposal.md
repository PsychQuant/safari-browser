## Why

Foundation performs five or seven literal replacements per escaped string (#618).

## What Changes

- Compare one UTF-8 pass with the original replacements and retain byte-for-byte behavior.

## Non-Goals

Preserve literal quoting conventions and public signatures.

## Capabilities

### Modified Capabilities

- `unit-tests` — Literal escaping parity

## Impact

StringExtensionsTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
