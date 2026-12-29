## MODIFIED Requirements

### Requirement: Exec subprocess stderr delivery
The subprocess dispatcher SHALL drain stdout and stderr concurrently. It SHALL forward stderr for successful and failed steps without inserting diagnostics into stdout JSON values. The `message` of a failed step SHALL be the stderr of its command without the lines at its front that begin with `note: ` or `[daemon fallback: `, which say what happened on the way and not what failed (#377, #379); those lines SHALL still go to stderr. Nothing behind the first other line SHALL be left out, and a stderr of nothing but such lines SHALL be the message as it is.

#### Scenario: The message of a failed step
- **WHEN** the command of a step writes a note and then fails
- **THEN** the message of the step starts with the error.

##### Example: what the message starts with

| stderr of the command | Message |
| --------------------- | ------- |
| the note about `--window 2`, then `Error: no window` | `Error: no window` |
| `[daemon fallback: …]`, the note, `[daemon fallback: …]`, `Error: no window`, `note: of the page` | `Error: no window` and `note: of the page` |
| `Error: no window`, then the note | both lines |
| the note alone | the note |

#### Scenario: Both pipes exceed capacity
- **WHEN** a subprocess writes more than 128 KiB to both stdout and stderr before exiting
- **THEN** dispatch completes and preserves all output without waiting for an undrained pipe.
