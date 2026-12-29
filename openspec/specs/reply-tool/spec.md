# reply-tool Specification

## Purpose

TBD - created by archiving change 'realtime-vision-channel'. Update Purpose after archive.

## Requirements

### Requirement: Execute safari-browser commands via reply tool

The system SHALL expose an MCP tool named `safari_action` that Claude Code can call to execute safari-browser CLI commands through the channel.

#### Scenario: Click via reply tool

- **WHEN** Claude Code calls `safari_action({ command: "click", args: ["button.submit"] })`
- **THEN** the channel server executes `safari-browser click "button.submit"` and returns the result

#### Scenario: Fill via reply tool

- **WHEN** Claude Code calls `safari_action({ command: "fill", args: ["input#email", "user@example.com"] })`
- **THEN** the channel server executes `safari-browser fill "input#email" "user@example.com"` and returns the result


<!-- @trace
source: realtime-vision-channel
updated: 2026-04-08
code:
-->

---
### Requirement: Return command output

The system SHALL return the stdout of the safari-browser command as the tool result content. When the command succeeded and wrote to stderr as well, that text SHALL follow after a line `[stderr]`: it can say that the command named no tab and used the one in front (non-interference, "What the person is looking at stays"). When the command ended with another exit status than 0, the result SHALL be an error with what it wrote to stderr, or with `exit <code>` when it wrote nothing there. When it was stopped or did not start, the error SHALL say so after what it wrote to stderr, which can be a note only. The path of the program SHALL NOT be added.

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
| spaces only | the signal SIGKILL | `it was ended by SIGKILL` |
| nothing | it ran out of time | `it took too long and was stopped` |
| `note: x` | it ran out of time | `note: x`, an empty line, and `it took too long and was stopped` |
| nothing | there is no such program | `the program was not found` |

---
### Requirement: Command validation

The system SHALL reject commands that are not valid safari-browser subcommands.

#### Scenario: Invalid command

- **WHEN** Claude Code calls `safari_action({ command: "rm", args: ["-rf", "/"] })`
- **THEN** the tool returns an error indicating the command is not a valid safari-browser subcommand

<!-- @trace
source: realtime-vision-channel
updated: 2026-04-08
code:
-->
