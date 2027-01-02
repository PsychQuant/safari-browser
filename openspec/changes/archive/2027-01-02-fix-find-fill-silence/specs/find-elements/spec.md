## MODIFIED Requirements

### Requirement: Element not found handling

The system SHALL exit with non-zero status when no element matches the find criteria. It SHALL do so as well when the page does not say whether one does, and the error SHALL then not say that an element was found or that none was: code that fails in the page answers nothing.

#### Scenario: No match found

- **WHEN** user runs `safari-browser find text "NonexistentText" click`
- **THEN** the CLI exits with non-zero status and stderr says that no element matches

##### Example: what the error says

| `find` | The error begins with |
| --- | --- |
| `text`, `role`, `label` or `placeholder` with `it's not here`, which no element has | `find text 'it'\''s not here': no element has it on this page`, with the word that was given for `text` |
| the same with an empty value | `find text '': an empty text`; the page is not asked, since an empty text would be in its first element |

#### Scenario: The page does not answer the search

- **WHEN** the code of the search fails in the page, or the tab runs none
- **THEN** the CLI exits with non-zero status, the error says that the page gave no answer to the search, and nothing is done in the page; for `fill`, which looks and fills in one step, a tab that gives no answer makes the error say that it is not known whether it was done

##### Example: each way to look

| `find` | Result |
| --- | --- |
| `text`, `role`, `label` or `placeholder`, in a page whose `querySelectorAll` throws | the error names the search, and nothing is clicked |

##### Example: a page that says nothing at a later step

- **GIVEN** a page that has the element, and says nothing from the search, the look at what covers the element, or the action on
- **WHEN** `find role x click` or `find role x fill hello` runs
- **THEN** the command fails and the error says that the page gave no answer, and for the action also that it is not known whether it was done
