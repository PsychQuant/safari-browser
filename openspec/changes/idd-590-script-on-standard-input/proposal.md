# Proposal: idd-590-script-on-standard-input

## Why

Each command without the daemon started `osascript` with its script as an argument. Other programs of the same person can read that while it runs: the address of a tab with what is in its query, and the code given to `js` (#590, point 6). Values from `--arg-env` were kept out of it since #493, everything else was not. A script was also limited to what the arguments of a process can hold.

## What Changes

- Scripts are given to `osascript` on its standard input.

## Non-Goals

- The log of the daemon is not changed: it shortens addresses already (#230).
- Scripts that are the same for everybody stay arguments.

## Impact

- Affected specs: `document-targeting`
- Affected code:
  - New: Tests/SafariBrowserTests/ScriptOnStandardInputTests.swift
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Tests/SafariBrowserTests/SourceFormDaemonPathTests.swift, CLAUDE.md, CHANGELOG.md

Refs #590
