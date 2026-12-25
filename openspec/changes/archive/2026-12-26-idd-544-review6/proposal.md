## Why

The sixth review of #544, #550, #551, #552, #558, #560 and #567 found no wrong behaviour. A sentence of the specification of `snapshot` that is new here did not say that a link without a text is listed with its address, and it did not say that an `input` without a value has no `value`. The test had text and password fields only, so a version that hides the value of every other kind of field would have passed.

## What Changes

- The specification of `snapshot` says what is printed for a link without a text, and that only an `input` that is filled in has a `value`.
- The test of the password fields has an email field and a link.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `snapshot`: a link without a text, and an `input` without a value

## Impact

- Affected specs: snapshot
- Affected code:
  - Modified: Tests/SafariBrowserTests/SnapshotPasswordTests.swift
  - New: (none)
  - Removed: (none)
