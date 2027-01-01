## ADDED Requirements

### Requirement: Validate find actions locally

The command SHALL reject unknown actions and missing fill values before using Safari. An explicitly empty fill value SHALL remain valid.

#### Scenario: Invalid action on a named window

- **WHEN** a user requests an unknown action or omits the fill value with --window 1
- **THEN** the CLI returns an argument error and sends no AppleScript.
