## MODIFIED Requirements

### Requirement: A script reaches Safari with its characters as they are

The characters of an argument (the code of `js`, the text of `fill` and `type`, a selector, a key) SHALL reach the page as they were given, with and without a daemon, inside MCP and outside. A character that Unicode can also write as a letter and a mark (`é`, `が`, `한`) SHALL NOT be taken apart, and one that was given apart SHALL NOT be put together. This holds for every program that the CLI starts: `osascript`, which reads its script from its standard input, and a step of `exec` or `script run` that runs as a command of its own (#566). Outside of MCP such a program SHALL be started as Foundation's `Process` starts it: with the same environment, folder, streams, signals, group and open files, it ends in the same way, and it is not started in the same cases. There are two exceptions, a closed list. The characters of its arguments, and those of an environment that it is given instead of the one of its parent, are as they were given. And a NUL in an argument or in such an environment is an error, for which `Process` ends the whole program; this error and this care for the characters are the same inside MCP. A program that is given no environment SHALL get the one of its parent byte for byte, inside MCP as well: also bytes that are no text, an entry without a name or without `=`, and a name that is there twice. For a stream that is closed it gets the null device.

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
- **WHEN** each of the two starts it with the streams of the parent, with none, with the null device, with pipes, with a file and with streams that are closed, with and without an environment of its own, also one with a name that is empty or has `=`, and while the parent ignores and blocks signals
- **THEN** both programs write the same and end the same
- **AND** neither starts a file that is not there, a folder, or a file that is no program

##### Example: an environment that is no text

- **GIVEN** a parent whose environment is `=without a name`, `NO EQUALS SIGN`, `TWICE=1`, `TWICE=2`, `BYTES=a` with the bytes FF 62 behind it, an entry whose name is the byte FE, and `K=é` with U+00E9
- **WHEN** each of the two starts `/usr/bin/env` without an environment of its own
- **THEN** both print these entries, in this order and with these bytes

##### Example: a NUL in what it is given

- **GIVEN** an argument, or a name or a value of an environment, with a NUL
- **WHEN** the CLI starts a program with it, inside MCP or outside
- **THEN** it is an error and nothing is started
