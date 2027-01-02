## MODIFIED Requirements

### Requirement: The text of a page in an error does not act on the terminal

A page chooses the text of what it throws, and of its elements. In the error of a command, a text that comes from the page SHALL have no control character in it (#581). Each of these characters SHALL be shown as an escape: the C0 controls, line breaks and tabs included, DEL, the C1 controls, U+2028 and U+2029, and the characters that turn the direction of a text (U+061C, U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069). A line break is `\n`, a carriage return `\r`, a tab `\t`, and any other one `\u{…}` with its number in hexadecimal digits. All other characters SHALL stay as they are, quotation marks and backslashes included (the name of an element that is no frame is in small letters), so a text that is escaped twice is the same as one that is escaped once.

The texts of the page are these, a closed list:

- What it threw, in `JavaScript error: `, its message in the error of `upload --js`, with `--frame` too, what it threw in that of `save-image --with-cookies`, and in that of a selector which `screenshot --element` or `save-image` cannot use.
- The name, the id, the classes and the text of an element that such an error names or lists.
- The address of a resource in the errors of `save-image`, and its scheme by itself.
- The titles of the windows that `screenshot` cannot tell apart.

The texts of the tool in the same error, such as the hint about `eval()`, SHALL stay as they are, and SHALL be chosen by what the page said, before it is escaped. The text that a command prints on stdout as its answer SHALL be the one that the page gave, without escapes. A listing with one line for each thing, as `snapshot`, `documents` and `tabs` print, is no such answer: what the page wrote in it has escapes (requirement "One line for each element" of `snapshot`). The messages that `console` and `errors` print are none either (requirement "A message of a page is told from the next one" of `debug-tools`). An answer whose text begins with a character that joins the one in front of it, such as a combining accent, SHALL be read as an answer.

#### Scenario: A page throws control characters

- **WHEN** a command fails with a text of the page in its error
- **THEN** the text has escapes in place of its control characters

##### Example: the error of each kind of command

- **GIVEN** a page that throws a text with ESC, a line break, BEL, U+009B, U+202E and U+2028 in it
- **WHEN** `js`, `js --large`, `click`, `click --mark-tab`, `get text` and `is exists` run
- **THEN** each error ends with `\u{1B}`, `\n`, `\u{7}`, `\u{9B}`, `\u{202E}` and `\u{2028}` in the place of these characters

##### Example: an ordinary message

- **GIVEN** a page that throws `Can't find "a\b"` and text in other scripts
- **WHEN** `js` and `js --large` run
- **THEN** the message is what the page said, character by character
- **AND** the hint about `eval()` keeps its line breaks

##### Example: what a command prints

- **WHEN** the code of `js` or `js --large` answers with such a text
- **THEN** stdout has it as the code gave it, character by character, and the line end behind it as before

##### Example: a text that is shown twice

- **WHEN** a text that has been escaped is escaped again
- **THEN** it does not change

##### Example: the texts of an element

- **GIVEN** a page that answers a selector which is not valid, an element without an address, an element that is not supported, or several elements, with control characters in its texts
- **WHEN** `screenshot --element` or `save-image` reads the answer
- **THEN** the error has escapes in their place

##### Example: the titles of windows

- **GIVEN** two windows with the same bounds and the same title, which has control characters in it
- **WHEN** `screenshot --window 1` cannot tell them apart
- **THEN** the error lists the titles with escapes in their place

##### Example: a check of a script

- **WHEN** the code of a `before` or an `after` throws such a text
- **THEN** the error of the check has each escape once: `\n`, and not `\\n`

##### Example: upload and save-image

- **WHEN** the page throws an error with such a message while `upload --js` puts the file in the field, or `save-image --with-cookies` runs
- **THEN** the error has escapes in the place of its control characters
