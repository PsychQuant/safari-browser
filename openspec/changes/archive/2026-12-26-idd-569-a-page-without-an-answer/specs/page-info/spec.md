## ADDED Requirements

### Requirement: An empty value is told from no answer

A command that prints a value from the page SHALL tell a value that is empty from a page that gave no answer (#569). For an empty value it prints what it prints for one, and ends with exit status 0. When the page gave no answer, the command SHALL fail with an error which says so, and print nothing. Safari answers nothing for a value that is too large for one answer as well. So an empty answer SHALL be asked about once more, by the length of the value, and a value that is not empty SHALL then be read in parts.

This holds for these commands, a closed list: `get text`, `get html`, `get value`, `get attr`, `get count`, `get box`, `is` with each of its subcommands, `storage local get`, `storage session get`, `cookies get`, `console` and `errors`.

#### Scenario: An empty value is told from no answer

- **WHEN** a command of the list reads a value and the page answers nothing
- **THEN** the value is printed when there is one, and the command fails when the page says nothing at all

##### Example: what is printed

| The page | `get value "#x"` prints | Exit status |
| -------- | ----------------------- | ----------- |
| the value is `abc` | `abc` | 0 |
| the value is empty | an empty line | 0 |
| runs no script yet | nothing, and the error says that the page gave no answer | not 0 |

The same holds for each command of the list, with what it prints for an empty value.

##### Example: a large value

- **GIVEN** a value of 300002 characters, more than Safari gives in one answer
- **WHEN** `get value`, `get attr`, `get text`, `get html`, `storage local get`, `cookies get` or `console` reads it
- **THEN** all of it is printed
