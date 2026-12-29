## MODIFIED Requirements

### Requirement: Fail-closed on user-visible ambiguity

When a target selector resolves to more than one Safari tab in a way that a human would also find ambiguous (e.g., two tabs with URLs both containing the same substring), the command SHALL fail-closed with a `ambiguousWindowMatch` error that lists all matching tabs, rather than silently choosing one. A command that names no target while several windows are open is ambiguous in the same way, and is refused (document-targeting, "Several windows need a target", #287).

Silent first-match behavior MAY be exposed as an opt-in through a `--first-match` flag. When `--first-match` is used, the command SHALL still emit a stderr warning enumerating all matches and indicating which one was selected, so that debugging remains possible.

#### Scenario: Ambiguous URL substring fails closed

- **WHEN** Safari has two tabs whose URLs both contain the substring `plaud`
- **AND** user runs any targeted subcommand with `--url plaud`
- **THEN** the command SHALL exit with `ambiguousWindowMatch` listing both matching tabs with window and tab-in-window indices
- **AND** no AppleScript side effect SHALL be performed against either tab

#### Scenario: --first-match opt-in logs selection

- **WHEN** user runs `safari-browser js --url plaud --first-match "document.title"` and two tabs match `plaud`
- **THEN** the command SHALL select the first matching tab deterministically
- **AND** SHALL emit a stderr warning listing all matching tabs and indicating which was chosen
