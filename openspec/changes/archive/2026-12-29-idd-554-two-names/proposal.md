## Why

A file with the key `profile` twice named two profiles. The parser takes one of them and says nothing, so commands could run in a profile that the person did not mean (#554).

## What Changes

- A settings file that names a profile more than once cannot be used.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `preferred-profile`: the key twice is a setting that cannot be used

## Impact

- Affected specs: preferred-profile
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/PreferredProfile.swift, README.md
  - New: (none)
  - Removed: (none)
