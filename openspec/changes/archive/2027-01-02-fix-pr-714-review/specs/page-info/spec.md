## ADDED Requirements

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
