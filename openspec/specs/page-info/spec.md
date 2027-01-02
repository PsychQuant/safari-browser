# page-info Specification

## Purpose

TBD - created by archiving change 'phase1-core-cli'. Update Purpose after archive.

## Requirements

### Requirement: Get current URL

The system SHALL print the target document's URL to stdout using Safari's native `URL` property. The default target SHALL be `document 1` (equivalent to the front window's current tab in single-window usage). Any global targeting flag (`--url`, `--window`, `--tab`, `--document`) SHALL redirect the query to the resolved document. The query SHALL use a document-scoped AppleScript reference (`URL of document N` or equivalent) so that modal file dialog sheets on the front window do NOT block the request.

#### Scenario: Get URL with default target

- **WHEN** user runs `safari-browser get url`
- **THEN** stdout contains the URL of `document 1`

#### Scenario: Get URL from specific document by URL substring

- **WHEN** Safari has two documents `[https://example.com/, https://web.plaud.ai/]`
- **AND** user runs `safari-browser get --url plaud url`
- **THEN** stdout contains `https://web.plaud.ai/`

#### Scenario: Get URL while modal file dialog is open

- **WHEN** Safari's front window has an open modal file dialog sheet
- **AND** user runs `safari-browser get url`
- **THEN** the command SHALL return the document's URL within the default process timeout
- **AND** the command SHALL NOT hang waiting for the sheet to be dismissed


<!-- @trace
source: multi-document-targeting
updated: 2026-04-13
code:
-->

---
### Requirement: Get page title

The system SHALL print the target document's title to stdout using Safari's native `name` property of the tab, because the document of a window is named like the window, with the profile in front of the title (#599, `document-targeting`). The default target SHALL be the current tab of the front window. Global targeting flags SHALL redirect the query. A file panel or a question of the page SHALL NOT keep it from answering.

#### Scenario: Get title with default target

- **WHEN** user runs `safari-browser get title`
- **THEN** stdout contains the title of the current tab of the front window, without the name of a profile

#### Scenario: Get title by window index

- **WHEN** user runs `safari-browser get --window 2 title`
- **THEN** stdout contains the title of the current tab of window 2, without the name of a profile

---
### Requirement: Get page text

The system SHALL print the target document's plain text content to stdout using Safari's native `text` property on the document object. The default target SHALL be `document 1`. Global targeting flags SHALL redirect the query. This query SHALL use document-scoped access.

#### Scenario: Get text with default target

- **WHEN** user runs `safari-browser get text`
- **THEN** stdout contains the visible text content of `document 1`

#### Scenario: Get text from targeted document

- **WHEN** user runs `safari-browser get --document 2 text`
- **THEN** stdout contains the visible text content of `document 2`


<!-- @trace
source: multi-document-targeting
updated: 2026-04-13
code:
-->

---
### Requirement: Get page source

The system SHALL print the target document's HTML source to stdout using Safari's native `source` property on the document object. The default target SHALL be `document 1`. Global targeting flags SHALL redirect the query. This query SHALL use document-scoped access.

#### Scenario: Get source with default target

- **WHEN** user runs `safari-browser get source`
- **THEN** stdout contains the full HTML source of `document 1`

#### Scenario: Get source from targeted document by URL

- **WHEN** Safari has two documents and user runs `safari-browser get --url plaud source`
- **THEN** stdout contains the HTML source of the document whose URL contains `plaud`

<!-- @trace
source: multi-document-targeting
updated: 2026-04-13
code:
-->

---
### Requirement: An empty value is told from no answer

A command that prints a value from the page SHALL tell a value that is empty from a page that gave no answer (#569), but for `get url`, `get title` and `get source`, which ask Safari and run no code in the page. For an empty value it prints what it prints for one, and ends with exit status 0. When the page gave no answer, the command SHALL fail with an error which says so, and print nothing. Safari answers nothing for a value that is too large for one answer as well. So an empty answer SHALL be asked about once more, by the length of the value (not for `get count`, `get box` and `is`, whose value is never empty: there it is the error at once), and a value that is not empty SHALL then be read in parts. What the page throws when the value is read SHALL be the error of the command, as `JavaScript error: ` and what the page said, whether the selector is not valid or something else went wrong. When the value is read in parts, nothing is left of what the page said, and the error SHALL say that the page threw one; when the page says nothing to that question either, the error SHALL say that it gave no answer. When a URL flag named the tab and Safari gave an id for its window, the later questions go to the tab at that place of that window, if its address still matches: another tab with the same address that has come to stand there is not told from it. Otherwise they go to the tab that is at that place by then: the current one of the window that an id names, the one with that number, or the one in front. `get value`, `get attr`, `storage local get`, `storage session get` and `cookies get` SHALL print what the value begins with as it is, also when a daemon reads it. A daemon cuts off the whitespace at the end of a value that it reads in one answer, and at both ends of one that `get text` or `get html` reads so; a value that is read in parts keeps it.

This holds for these commands, a closed list: `get text`, `get html`, `get value`, `get attr`, `get count`, `get box`, `is` with each of its subcommands, `storage local get`, `storage session get`, `cookies get`, `console` and `errors`. `get text` is one of them with and without a selector. `snapshot` SHALL fail too when the page says nothing or throws.

#### Scenario: An empty value is told from no answer

- **WHEN** a command of the list reads a value and the page answers nothing
- **THEN** the value is printed when there is one, and the command fails when the page says nothing at all

##### Example: what is printed

| The page | `get value "#x"` prints | Exit status |
| -------- | ----------------------- | ----------- |
| the value is `abc` | `abc` | 0 |
| the value is empty | an empty line | 0 |
| runs no script yet | nothing, and the error says that the page gave no answer | not 0 |

The same holds for each command of the list. For an empty value `get text` with a selector, `console` and `errors` print nothing, and `cookies get --json` prints `{}`.

##### Example: what the page throws

- **GIVEN** a cookie whose value is `100%`, which cannot be decoded
- **WHEN** `cookies get k` or `cookies get --json` reads it
- **THEN** the error is `JavaScript error: URIError` and what the page says, and nothing is printed
- **AND** `snapshot -s 'a['`, and `get text` on a page without a body, fail with an error that begins with `JavaScript error: `, and print nothing

##### Example: a snapshot

- **WHEN** `snapshot` or `snapshot --page` runs on a tab that runs no script yet
- **THEN** the error says that the page gave no answer, and nothing is printed

##### Example: what a value begins with

- **GIVEN** a value that begins with two spaces, with a line end, with `=`, with `!`, or with an accent that has no letter in front of it
- **WHEN** `get value`, `get attr`, `storage local get` or `cookies get` reads it, with or without a daemon
- **THEN** the value is printed as it is

##### Example: what a daemon cuts off

- **GIVEN** a value `abc` with two spaces in front and two behind
- **WHEN** a daemon reads it
- **THEN** `get value` and `storage local get` print the two spaces in front and not those behind, and `get text "#x"` and `get html "#x"` print `abc`
- **AND** without a daemon each of them prints the value as it is

##### Example: a large value of another profile

- **GIVEN** a value of 300001 characters, and `--profile` with the name of a profile whose window is not in front
- **WHEN** `get value`, `storage local get`, `cookies get` or `console` reads it
- **THEN** every question goes to the window of that profile

##### Example: a large value

- **GIVEN** a value of 300002 characters, more than Safari gives in one answer
- **WHEN** `get value`, `get attr`, `get text`, `get html`, `storage local get`, `cookies get` or `console` reads it
- **THEN** all of it is printed

##### Example: an array

- **GIVEN** a custom element whose value is the array `['!a', 'b']`, or one with a second item of 300,001 characters
- **WHEN** `get value` reads it
- **THEN** its items are printed with a comma and a space between them, the first as `!a, b`, the second one read in parts and whole
- **AND** a value that is a number is printed also on a page that has put something else in the place of `Array.isArray`

##### Example: the page stops answering while a large value is read

- **GIVEN** a value that is read in parts, and a page that threw when it was read and says nothing when it is asked how far the read came
- **WHEN** the command ends
- **THEN** the error says that the page gave no answer, not that it threw one

---
### Requirement: One question for an element

`get text` and `get html` with a selector SHALL ask the page once when the answer comes: for an element with content, however long, for one without content, and when there is no such element. The answer SHALL tell these from each other and from no answer, whatever the content is. The content SHALL be read in parts only when no answer came that can be used and the page then gives a length that is not 0. When it gives a length of 0, the element is empty, and the command SHALL end as for an empty element.

#### Scenario: One question for an element

- **WHEN** `get text "#x"` or `get html "#x"` runs in a tab whose address does not change
- **THEN** the page is asked as often as the examples say

##### Example: an answer that comes

- **GIVEN** an element that is empty, or whose content is `a`, an emoji, `MISSING`, or `=` with an accent on it and `42` behind it
- **WHEN** the command reads it
- **THEN** one script runs in the page, and what is printed is the content: for the empty element nothing with `get text`, and an empty line with `get html`

##### Example: a long content that Safari gives

- **GIVEN** an element whose content has more than 1,000,000 units
- **WHEN** the command reads it
- **THEN** all of it is printed, and one script ran in the page

##### Example: a long content that Safari does not give

- **GIVEN** an element with 262,147 units of content, and a Safari that answers nothing for that many
- **WHEN** the command reads it
- **THEN** all of it is printed, and nothing that the command stored is left in the page

##### Example: an empty element at the second question

- **GIVEN** a page that gives no answer to the first question, and has the element without content when the length is asked for
- **WHEN** the command reads it
- **THEN** it prints what it prints for an empty element, and ends with exit status 0

<!-- @trace
source: fix-pr-714-review
updated: 2027-01-02
code:
  - docs/roundtrip-benchmark.md
  - Tests/SafariBrowserTests/ResultSlotGetTests.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Tests/SafariBrowserTests/PageRoundTripTests.swift
-->
