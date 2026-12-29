## ADDED Requirements

### Requirement: A script reaches Safari with its characters as they are

The characters of an argument (the code of `js`, the text of `fill` and `type`, a selector, a key) SHALL reach the page as they were given, with and without a daemon, inside MCP and outside. A character that Unicode can also write as a letter and a mark (`é`, `が`, `한`) SHALL NOT be taken apart, and one that was given apart SHALL NOT be put together. This holds for every program that the CLI starts: `osascript` with a script in its argument, and a step of `exec` or `script run` that runs as a command of its own (#566).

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
