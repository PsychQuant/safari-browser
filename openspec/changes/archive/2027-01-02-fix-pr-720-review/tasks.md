## 1. The log of the daemon

- [x] 1.1 The masking tests call `formatRequest`, no assertion weaker than before (Daemon log redaction)
- [x] 1.2 `redactParams`, `truncateResult` and `formatEntry` are gone

## 2. `daemon logs --tail N`

- [x] 2.1 Tests for each Example of "The last lines of the log"; the one of the link seen failing first
- [x] 2.2 `LogTail.read` follows a link and still refuses what is not a regular file (Daemon subcommand group for lifecycle management)

## 3. Specs

- [x] 3.1 `openspec/specs/performance-logging` is gone
