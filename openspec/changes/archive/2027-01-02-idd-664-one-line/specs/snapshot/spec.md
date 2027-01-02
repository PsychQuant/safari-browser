## ADDED Requirements

### Requirement: One line for each element

The text of a snapshot, with and without `--page`, SHALL have one line for each thing that it lists, whatever the page wrote in it. A line end, another control character, and a character that changes the direction of text SHALL be shown as an escape, such as `\n` or `\u{1B}`. Where the listing folds a run of whitespace into one space, as in the text of an element, a heading, the name of a table or an address, a line end is such a space. Other text SHALL be printed as it is. With `--json` none of these escapes is used: a line end or a control character in a value stays the one that the page wrote.

#### Scenario: A label with a line end

- **WHEN** a label, a value, a message, a title or a name that a page wrote has a line end or an escape sequence
- **THEN** the listing has no further line for it, and no character in it acts on the terminal

##### Example: a button that looks like two

- **GIVEN** a button of `type="button"` whose `aria-label` is `x`, a line end, and `@e99  button  "Pay"`
- **WHEN** `snapshot` runs
- **THEN** it prints the one line `@e1  button  aria-label="x\n@e99  button  "Pay""`

#### Scenario: The text as it is with --json

- **WHEN** the same page is read with `--json`
- **THEN** the label in the value is the one of the page, with the line end
