## MODIFIED Requirements

### Requirement: Return command output

The system SHALL return the stdout of the safari-browser command as the tool result content. When the command succeeded and wrote to stderr as well, that text SHALL follow after a line `[stderr]`: it can say that the command named no tab and used the one in front (non-interference, "What the person is looking at stays"). When the command failed, the result SHALL be an error with what it wrote to stderr, or, when it wrote nothing there, with `exit <code>`, the signal that ended it, or why it could not be run. The path of the program SHALL NOT be added.

#### Scenario: Get URL via reply tool

- **WHEN** Claude Code calls `safari_action({ command: "get", args: ["url"] })`
- **THEN** the tool result contains the current page URL

##### Example: a note on stderr

- **GIVEN** a command that prints `https://a.example/`
- **WHEN** it writes `note: x` to stderr, or nothing
- **THEN** the result is the address, an empty line, `[stderr]` and the note, or the address alone

#### Scenario: A command that fails

- **WHEN** the command ends with another exit status than 0, or does not run
- **THEN** the result is an error that says why

##### Example: with and without a message

| stderr | The command ended with | The error says |
| --- | --- | --- |
| `Error: no tab` | 1 | `Error: no tab` |
| nothing, as `tab is-marked` on a tab without a marker | 1 | `exit 1` |
| spaces only | the signal SIGKILL | `SIGKILL` |
| nothing | it ran out of time | `spawnSync ETIMEDOUT` |
