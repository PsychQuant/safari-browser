## ADDED Requirements

### Requirement: A message of a page is told from the next one

`console` and `errors` SHALL print each message that was captured from the start of a line, and SHALL indent its further lines by four spaces. A line feed, a carriage return, and the two together each end a line of a message. Every other control character but a tab, and a character that changes the direction of text, SHALL be shown as an escape, such as `\u{1B}`. A tab SHALL stay.

#### Scenario: A message with several lines

- **WHEN** a page logs a message with several lines, or an error has such a text, and then another one
- **THEN** the further lines of the first are indented, the next message begins at the start of a line, and no character of them writes over what is above

##### Example: a message that looks like two

- **GIVEN** a page that calls `console.log` with `first`, a line end and `[error] forged`, and then with `last`
- **WHEN** `console` runs
- **THEN** it prints `first`, `    [error] forged` and `last`, each on a line

#### Scenario: Nothing was captured

- **WHEN** no message was captured
- **THEN** nothing is printed
