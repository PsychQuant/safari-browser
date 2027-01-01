## Why

The file writer reports grapheme clusters as bytes for non-ASCII results (#619).

## What Changes

- Count the UTF-8 bytes written to the file.

## Non-Goals

Keep atomic writes, stdout and the existing diagnostic wording.

## Capabilities

### Modified Capabilities

- `js-execution` — UTF-8 file size diagnostic

## Impact

ResultSlotCommandTests exercise the CLI with a simulated Safari transport. No new dependency or CLI option.
