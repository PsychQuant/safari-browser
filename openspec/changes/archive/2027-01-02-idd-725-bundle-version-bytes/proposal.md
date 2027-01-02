## Why

`scripts/release.sh` puts `CFBundleVersion` in a shell variable before it compares it with the tag. The shell drops a NUL, so a value that is not the version passes. When the value is not a string, the message says neither what the file holds nor that it holds nothing (#725).

## What Changes

- The script compares the bytes of the value with the tag, without a shell variable in between.
- When it stops, the message tells apart a value that differs, a value that is not a string, and no value.

## Impact

- Affected specs: build-and-install
- Affected code:
  - Modified: scripts/release.sh, scripts/release-test.sh, CLAUDE.md
