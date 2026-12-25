## MODIFIED Requirements

### Requirement: Return command output

The system SHALL return the stdout of the safari-browser command as the tool result content. When the command succeeded and wrote to stderr as well, that text SHALL follow after a line `[stderr]`: it can say that the command named no tab and used the one in front (non-interference, "What the person is looking at stays").

#### Scenario: Get URL via reply tool

- **WHEN** Claude Code calls `safari_action({ command: "get", args: ["url"] })`
- **THEN** the tool result contains the current page URL

##### Example: a note on stderr

- **GIVEN** a command that prints `https://a.example/`
- **WHEN** it writes `note: x` to stderr, or nothing
- **THEN** the result is the address, an empty line, `[stderr]` and the note, or the address alone
