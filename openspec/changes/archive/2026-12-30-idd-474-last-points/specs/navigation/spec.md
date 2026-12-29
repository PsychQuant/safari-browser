## MODIFIED Requirements

### Requirement: Navigation away from a PDF is read back

When `open` navigates an existing tab with `do JavaScript` and the document it leaves reports the content type `application/pdf` or `text/pdf`, the system SHALL mark that document with a property whose name no other call has, and read from the document in that tab, not from the tab's URL property, whether it has the mark, until it does not or 5 seconds have passed. The last read SHALL begin when the 5 seconds have ended, unless an earlier one was still being answered then, and SHALL take the mark away. Each read is given until one second after the 5 seconds to answer, and one that begins later than the 5 seconds (the process was paused) one second of its own; an answer that comes later does not count. A read that was under way when the 5 seconds ended is not made again when it fails. The mark can stay until the document is replaced when the wait is cancelled, when the last read gets no answer (the page may or may not have run it), when it was not made because an earlier one was still being answered, when a read finds a document without the mark, because another tab came to the place, or when no read is made because the number of the tab or the id of its window cannot be read. A navigation that throws SHALL leave no mark. No read SHALL be made when the new address, as the page resolves it, has a fragment and is otherwise the PDF's (another place in the same document; an address that the page does not resolve to text is read back), when the document left is not a PDF, or when the navigation fell back to setting the tab's URL.

A document without the mark that began to load after the navigation SHALL end the wait without output, whatever its address. When it began SHALL be told by the time of an event that the page makes for the question, which counts from there, and is compared with the clock of this machine just before the navigation, less a tenth of a second; a global of the page named `performance` SHALL NOT change the answer (#539). A page that puts something else in the place of `document.createEvent` or `Date.now` can still give a wrong one. A document without the mark that began earlier, or that does not say when, SHALL end the wait with a note that it could not be checked, because the tab may have moved and another one be at its place (#464). When the last read still finds the mark, the system SHALL write one warning to stderr that says the tab still runs the PDF, shows the PDF's address without query or fragment, says that the new page may only be slow, and names `--new-tab`. When the last read gives no answer, or the PDF's document does not keep the mark, the system SHALL write a note that it could not be checked, and SHALL NOT say that the PDF stayed. The reads SHALL name the tab that the script navigated by its number and the id of its window, both read in that script when the target does not hold them, so that a tab or a window that comes to the front during the wait is not taken for the new page. When one of them cannot be read, no read is made and the note says so. A tab closed or opened to its left, or a tab moved, during the wait makes the reads look at another tab. That is noticed as said above, except when that tab too began to load after the navigation. In both cases the mark stays on the PDF's document until it is replaced. What the script answers SHALL hold the PDF's address only up to its `?` or `#`, because a daemon logs it. A wait that is cancelled SHALL end without an error, because the navigation is done. The exit status SHALL be the same in all these cases, and nothing is navigated again.

#### Scenario: A tab that shows a PDF keeps its document

- **WHEN** `open` navigates a tab that shows a PDF and the tab's document still has the mark when the wait ends
- **THEN** the command succeeds with one warning on stderr

##### Example: the old document answers

- **GIVEN** tab 2 of window id 7 showing `https://conf.example/program.pdf?token=SECRET`, whose document keeps its mark
- **WHEN** `safari-browser open https://conf.example/news --window-id 7 --tab-in-window 2` navigates that tab
- **THEN** the warning says that the tab still runs the PDF it showed before, `https://conf.example/program.pdf?…`, and names `--new-tab`

##### Example: another tab is shown meanwhile

- **GIVEN** window id 7, whose current tab 2 shows `https://conf.example/p.pdf` and keeps its document
- **WHEN** `safari-browser open https://conf.example/news --window-id 7` navigates it and the user goes to tab 3 during the 5 seconds
- **THEN** every read is of tab 2 of window id 7, and the warning is written

##### Example: the whole command

- **GIVEN** tab 2 of window id 7 showing `https://conf.example/p.pdf`, whose document stays
- **WHEN** user runs `safari-browser open https://conf.example/news --window-id 7 --tab-in-window 2`
- **THEN** stderr has the warning once, stdout is empty and the command succeeds

##### Example: each way to name the tab

- **GIVEN** window 1, whose id is 7 and whose current tab 2 shows `https://conf.example/p.pdf` and keeps its document, and an id that Safari tells before the navigation or only in it
- **WHEN** `open https://conf.example/news` navigates that tab, named by `--url p.pdf`, `--document 2`, `--window 1 --tab-in-window 2`, `--window 1` or `--replace-tab`, and another tab and another window come to the front during the 5 seconds
- **THEN** every read is of tab 2 of window id 7, and the warning is written

#### Scenario: A tab that shows a PDF goes to the page

- **WHEN** the tab's document has no mark before the wait ends, and it began to load after the navigation
- **THEN** the command succeeds and writes nothing

##### Example: a redirect is not a failure

- **GIVEN** a tab showing `https://conf.example/p.pdf`
- **WHEN** it is navigated to `https://conf.example/news` and the server sends it on to `https://login.example/`
- **THEN** nothing is written

##### Example: other pages are not read back

- **GIVEN** a tab showing a web page, or a PDF whose new address differs only after `#`
- **WHEN** it is navigated
- **THEN** nothing is read back

##### Example: a page with a global of that name

- **GIVEN** a tab that shows a PDF, and a new page whose script sets `performance` to a text
- **WHEN** the tab is navigated to it
- **THEN** it is the new page, and nothing is written

##### Example: the time that counts

- **GIVEN** a tab that shows a PDF, and Safari, which needs 0.4 s to list its tabs before the navigation and answers 0.3 s after the page got the new address
- **WHEN** the new page replaces the PDF, and it began to load when the page got the address
- **THEN** it is the new page, and nothing is written
- **AND** the time that a page is compared with is that of just before the navigation less 100 ms

#### Scenario: A tab that shows a PDF cannot be asked

- **WHEN** no read is answered before the wait ends, the PDF's document does not keep the mark, the number of the tab or the id of its window cannot be read, or the page at the place of the tab is not known to be the new one
- **THEN** the command succeeds with one note on stderr that does not say that the PDF stayed

##### Example: no answer, no mark

- **GIVEN** a tab showing `https://conf.example/p.pdf`
- **WHEN** it is navigated and every read fails, or the document already has a fixed property of the mark's name
- **THEN** the note says that it could not be checked, and which of the two it was

##### Example: another tab at its place

- **GIVEN** tab 2 of window id 7, which shows a PDF, and tab 3, whose page was loaded one second before the command began
- **WHEN** tab 2 is navigated and tab 1 is closed during the wait, so that the page of tab 3 is at place 2
- **THEN** the note says that the page at the place of the tab is not known to have loaded after the navigation, and nothing more is read

##### Example: its number cannot be read

- **GIVEN** the front window, whose current tab shows a PDF, while Safari does not tell the number of the tab or the id of the window
- **WHEN** `open https://conf.example/news --replace-tab` navigates it
- **THEN** the note says that it could not be read which tab it is, nothing is read back, and the PDF keeps its mark
