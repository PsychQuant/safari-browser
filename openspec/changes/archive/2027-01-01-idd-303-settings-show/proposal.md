# Proposal: idd-303-settings-show

## Why

Some settings of Safari decide what automation gets, and no command could read them: whether a download opens a panel (#388), and what a site may do (#303). A flow that downloads many files learned only at the first one that each of them waits for the person.

## What Changes

- `settings show` says where downloads go. With `--host` it also shows what Safari stores for that site.
- It reads only. The maintainer decided on 2026-12-30 that settings are queried and not changed, and that what cannot be found is reported as unknown.

## Interference and data sensitivity

Non-interfering: it reads files, and Safari does not have to run. The list of all sites with a setting is a long-term record of where the person has been. So the command shows one site that is named, and has no option that lists them.

## Non-Goals

- No setting is written. Most rows are synchronised to the other devices of the person.
- The general settings for sites, and those such as "prevent cross-site tracking", are not shown: where they are stored was not found.
- What a value means is not guessed. Only that of `Downloads` was measured.

## Impact

- New spec: `safari-settings`
- Affected specs: `document-targeting` (the list of commands that ask Safari for no page)
- Affected code:
  - New: Sources/SafariBrowser/Commands/SettingsCommand.swift, Tests/SafariBrowserTests/SettingsCommandTests.swift
  - Modified: Sources/SafariBrowser/SafariBrowser.swift, Tests/Fixtures/mcp-tool-names.txt, Tests/SafariBrowserTests/WindowChoiceTests.swift, Tests/SafariBrowserTests/MCPPersistentWorkerTests.swift, README.md, CLAUDE.md, Makefile, CHANGELOG.md

Refs #303, #388
