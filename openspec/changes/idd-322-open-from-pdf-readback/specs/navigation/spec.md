## ADDED Requirements

### Requirement: Navigation away from a PDF is read back

When `open` navigates an existing tab with `do JavaScript` and the document it leaves reports the content type `application/pdf`, the system SHALL mark that document and read from the document in that tab, not from the tab's URL property, whether it has the mark, until it does not or 5 seconds have passed. No read SHALL begin after 5 seconds. No read SHALL be made when the new address differs from the PDF's only in its fragment, when the document left is not a PDF, or when the navigation fell back to setting the tab's URL.

A document without the mark SHALL end the wait without output, whatever its address. When the last read still finds the mark, the system SHALL write one warning to stderr that says the tab still runs the PDF, shows the PDF's address without query or fragment, says that the new page may only be slow, and names `--new-tab`. When the last read gives no answer, the system SHALL write a note that it could not be checked, and SHALL NOT say that the PDF stayed. The reads name the tab as the navigation did; a tab closed to its left during the wait makes them look at its neighbour, which is not detected. The exit status SHALL be the same in all these cases, and nothing is navigated again.

#### Scenario: A tab that shows a PDF keeps its document

- **WHEN** `open` navigates a tab that shows a PDF and the tab's document still has the mark when the wait ends
- **THEN** the command succeeds with one warning on stderr

##### Example: the old document answers

- **GIVEN** tab 2 of window id 7 showing `https://conf.example/program.pdf?token=SECRET`, whose document keeps its mark
- **WHEN** `safari-browser open https://conf.example/news` navigates that tab
- **THEN** the warning says that the tab still runs the PDF it showed before, `https://conf.example/program.pdf?…`, and names `--new-tab`

#### Scenario: A tab that shows a PDF goes to the page

- **WHEN** the tab's document has no mark before the wait ends
- **THEN** the command succeeds and writes nothing

##### Example: a redirect is not a failure

- **GIVEN** a tab showing `https://conf.example/p.pdf`
- **WHEN** it is navigated to `https://conf.example/news` and the server sends it on to `https://login.example/`
- **THEN** nothing is written

##### Example: other pages are not read back

- **GIVEN** a tab showing a web page, or a PDF whose new address differs only after `#`
- **WHEN** it is navigated
- **THEN** nothing is read back
