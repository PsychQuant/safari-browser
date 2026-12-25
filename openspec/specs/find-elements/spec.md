# find-elements Specification

## Purpose

TBD - created by archiving change 'phase2-advanced-features'. Update Purpose after archive.

## Requirements

### Requirement: Find element by text content

The system SHALL find the first element whose textContent contains the given value and perform the specified action (click, fill, etc.).

#### Scenario: Find and click by text

- **WHEN** user runs `safari-browser find text "Submit" click`
- **THEN** the first element containing "Submit" in its textContent is clicked

#### Scenario: Find and fill by placeholder

- **WHEN** user runs `safari-browser find placeholder "Email" fill "user@example.com"`
- **THEN** the first input with placeholder "Email" is filled with the given text

---
### Requirement: Find element by ARIA role

The system SHALL find the first element with the given ARIA role attribute and perform the specified action.

#### Scenario: Find button by role

- **WHEN** user runs `safari-browser find role "button" click`
- **THEN** the first element with `role="button"` is clicked

#### Scenario: A value with a quote

The value of `role` and of `placeholder` SHALL be compared with the attribute as it is: a quote, a bracket or a backslash in it has no meaning of its own. `role` is the whole value, `placeholder` a part of it. An empty value matches nothing.

- **WHEN** the value that is given to `find role` or `find placeholder` has a character that a CSS selector gives a meaning
- **THEN** the element with that value is found

##### Example: which element is clicked

| Values in the page, in order | `find` | clicked |
| --- | --- | --- |
| `say "hi"`, `a\b`, `x]`, `it's`, a value of two lines | `role` with one of them | that one |
| `say "hi"`, `plain`, `a "plain" one` | `placeholder` `"hi` | the first |
| `say "hi"`, `plain`, `a "plain" one` | `placeholder` `plain` | the second |
| `say "hi"` | `role` `"hi` | none, and the command fails |
| `say "hi"` | `role` or `placeholder` with an empty value | none, and the command fails |

---
### Requirement: Find element by label

The system SHALL find the first input associated with a label containing the given text and perform the specified action.

#### Scenario: Find input by label

- **WHEN** user runs `safari-browser find label "Password" fill "secret"`
- **THEN** the input associated with the label containing "Password" is filled

---
### Requirement: Element not found handling

The system SHALL exit with non-zero status when no element matches the find criteria. It SHALL do so as well when the page does not say whether one does, and the error SHALL then not say that an element was found or that none was: code that fails in the page answers nothing.

#### Scenario: No match found

- **WHEN** user runs `safari-browser find text "NonexistentText" click`
- **THEN** the CLI exits with non-zero status and stderr says that no element matches

#### Scenario: The page does not answer the search

- **WHEN** the code of the search fails in the page, or the tab runs none
- **THEN** the CLI exits with non-zero status, the error says that the page gave no answer to the search, and nothing is done in the page

##### Example: each way to look

| `find` | Result |
| --- | --- |
| `text`, `role`, `label` or `placeholder`, in a page whose `querySelectorAll` throws | the error names the search, and nothing is clicked |
