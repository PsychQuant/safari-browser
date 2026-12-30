## MODIFIED Requirements

### Requirement: A script reaches Safari with its characters as they are

The characters of an argument (the code of `js`, the text of `fill` and `type`, a selector, a key) SHALL reach the page as they were given, with and without a daemon, inside MCP and outside. A character that Unicode can also write as a letter and a mark (`é`, `が`, `한`) SHALL NOT be taken apart, and one that was given apart SHALL NOT be put together. This holds for every program that the CLI starts: `osascript` with a script in its argument, and a step of `exec` or `script run` that runs as a command of its own (#566). Outside of MCP the characters of the arguments SHALL be the only thing in which such a program is started otherwise than Foundation's `Process` starts it: its environment, folder, streams, signals, group and open files, how it ends, and when it is not started at all.

#### Scenario: A script reaches Safari with its characters as they are

- **WHEN** a command has a text with such characters
- **THEN** the program that runs its script gets the same bytes in UTF-8

##### Example: without a daemon

| Argument | The child gets |
| -------- | -------------- |
| `é` as U+00E9 | U+00E9 |
| `が` as U+304C | U+304C |
| `한` as U+D55C | U+D55C |
| `e` and U+0301 | `e` and U+0301 |

#### Scenario: A program is started as Foundation starts it

- **WHEN** the CLI starts a program outside of MCP
- **THEN** the program sees what it sees when `Process` starts it

##### Example: what a program sees

- **GIVEN** a program that writes down its arguments, environment, folder, group, signals, streams and open files, and one that ends with a status or by a signal
- **WHEN** each of the two starts it with the streams of the parent, with none, with the null device, with pipes and with a file, with and without an environment of its own, and while the parent ignores and blocks signals
- **THEN** both programs write the same and end the same
- **AND** neither starts a file that is not there, a folder, or a file that is no program
