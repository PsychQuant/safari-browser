## MODIFIED Requirements

### Requirement: Exec subprocess stderr delivery
The subprocess dispatcher SHALL drain stdout and stderr concurrently. It SHALL forward stderr for successful and failed steps without inserting diagnostics into stdout JSON values. The `message` of a failed step SHALL be made of the stderr of its command without the lines at its front that begin with `note: ` or `[daemon fallback: `, which say what happened on the way and not what failed (#377, #379); those lines SHALL still go to stderr. When what is left begins with `Error: `, the message SHALL be what follows that: for an error that the daemon can have as well, that is what the daemon says of it (#244). Otherwise, and when nothing follows it, the message SHALL be `AppleScript error: ` and then what is left. The code SHALL be `appleScriptFailed` in each case. Nothing behind the first other line SHALL be left out, and a stderr of nothing but such lines SHALL be in the message as it is. When the command wrote nothing to stderr, the message SHALL be `AppleScript error: ` and what it wrote to stdout, as it is. Any other line in front of the error, such as a `warning: `, stays in the message.

#### Scenario: The message of a failed step
- **WHEN** the command of a step writes a note and then fails
- **THEN** the message of the step does not have the note.

##### Example: what the message is

| stderr of the command | Message |
| --------------------- | ------- |
| `Error: AppleScript error: JavaScript error: boom` | `AppleScript error: JavaScript error: boom` |
| `Error: ` and the text of an element that is not there | that text |
| the note about `--window 2`, then `Error: no window` | `no window` |
| `[daemon fallback: …]`, the note, `[daemon fallback: …]`, `Error: no window`, `note: of the page` | `no window` and `note: of the page` |
| `Error: no window`, then the note | `no window` and the note |
| the note alone | `AppleScript error: ` and the note |
| `Error: ` with nothing behind it | `AppleScript error: Error:` |
| `warning: --first-match resolved`, then the note, then `Error: no window` | `AppleScript error: ` and all three lines |
| nothing, and `not marked` on stdout | `AppleScript error: not marked` |
| nothing, and `Error: of the page` on stdout | `AppleScript error: Error: of the page` |

#### Scenario: Both pipes exceed capacity
- **WHEN** a subprocess writes more than 128 KiB to both stdout and stderr before exiting
- **THEN** dispatch completes and preserves all output without waiting for an undrained pipe.
