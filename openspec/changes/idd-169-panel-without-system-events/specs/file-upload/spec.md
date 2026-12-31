## ADDED Requirements

### Requirement: The window and its dialog are read without System Events

Once a native upload has started its worker, whether Safari is the frontmost application, which of its windows is in front, how many dialogs the window has, whether one of them has a dialog of its own, and which button confirms SHALL be read by the accessibility API or asked of Safari itself, and not by questions to System Events (#169): each of those took 70 to 160 ms on the Mac where it was measured, and an upload asks some fifty. The window SHALL be the one with the id of the target, wherever it stands. System Events SHALL be used for Safari's "Edit" menu only.

Safari can be busy for a moment, so what cannot be read SHALL be asked for again, five times in all. What still cannot be read SHALL be no answer: the worker SHALL then stop and do nothing further, as for a check that failed, and when the time of the upload is over by then, the error SHALL be the timeout. Only after the button was pressed or the page got the file, and when an error is worded, SHALL a dialog that cannot be read count as not known and stop nothing. It SHALL leave out none of the checks that "Upload command accepts full TargetOptions on all execution paths" asks for.

#### Scenario: The window and its dialog are read

- **WHEN** the worker asks about the window
- **THEN** it gets the answer for the window with that id

##### Example: what each question answers

- **GIVEN** window 902 in front of window 901, and in window 901 a page and a file dialog with the buttons "取消" and "上傳"
- **WHEN** the worker asks about window 901
- **THEN** it is not in front, it has one dialog, that has no dialog of its own, and the button is "上傳"
- **AND** window 902 has no dialog

##### Example: a panel in front of the window

- **GIVEN** a small panel of Safari in front of window 901, which is not a window with a page
- **WHEN** the worker asks whether window 901 is in front
- **THEN** it is, when Safari says that another window gets what is typed
- **AND** it is not, when the panel gets it, or Safari does not say which one does

##### Example: what cannot be read

- **GIVEN** a list of windows, a part of the window or a part of the dialog that gives no answer, no window with that id, or two
- **WHEN** the worker asks a question that needs it
- **THEN** there is no answer

##### Example: Safari is busy for a moment

| Answers to the same question | The worker |
| ---------------------------- | ---------- |
| none, none, "one dialog" | goes on |
| none, five times | stops, and says that the window could not be read |
| none, and then the time is over | stops with the timeout |

#### Scenario: The button of the file dialog

- **WHEN** the file is selected and the dialog is still open
- **THEN** the worker presses the one button with an exact name, once

##### Example: one named button

| Buttons in the dialog, or in a split group right in it | The button |
| ------------------------------------------------------ | ---------- |
| "取消" and one of "Open", "Upload", "打開", "開啟", "上傳" | that one |
| "取消" and "open", "Öpen", "Open…", "儲存", or one without a title | none |
| "Open" and "上傳" | none |
| "上傳" that is disabled | none, because it is disabled |

##### Example: no button

- **WHEN** there is no such button, or it is disabled
- **THEN** the upload stops, says which of the two it was, and presses nothing

##### Example: the press

- **WHEN** the button is about to be pressed
- **THEN** it is looked for again by the name that was read, and the time and the clipboard are looked at once more right before the press
- **AND** when it is another button by then, or one of these says no, nothing is pressed
- **AND** a press that Safari does not confirm counts as made, unless it is certain that it was not, and is never repeated; the page says whether it got the file

#### Scenario: Safari does not come to the front

- **GIVEN** macOS keeps another program in front, for example while it asks for a password
- **WHEN** Safari is not in front 10 seconds after it was asked to come there
- **THEN** the upload stops before the file field is clicked, and says that Safari did not come to the front, that nothing was clicked, and what to look for
- **AND** when the time of the upload is over before that, the error is the timeout

## MODIFIED Requirements

### Requirement: Upload command accepts full TargetOptions on all execution paths

The `upload` command SHALL accept `--url <pattern>`, `--window <n>`, `--tab <n>`, and `--document <n>` targeting flags regardless of whether the execution path is `--js` (JavaScript DataTransfer) or `--native` / `--allow-hid` (the file dialog). When targeting flags are supplied and the upload takes the native path, the system SHALL resolve the target through the native path resolver, after `--window <n>` was resolved to the window's id at command start (document-targeting, "Window number resolved to its id at command start"), and SHALL name the window `window id <id>` in every later step (document-targeting, "Window-level commands act on the window they resolved"): the AppleScript that checks a tab the resolution names and makes it current when it is not, the read that checks the target exists, and the script of the worker, which holds that one window from its first statement to its last. Without a targeting flag and without `--profile` the window is the one that is in front when the command starts, held by its id in the same way. When Safari gives no id for the window, the command SHALL fail without switching a tab or opening a file dialog; a page or a window that is not there says so first.

When the resolution names a tab, the read SHALL make, in its own AppleScript and before it reads, the three checks document-targeting asks of a step in a named tab: the window still has a tab at that position (else a document-not-found error), the tab is still the window's current tab, and, when it was found by its URL, it passes the URL check of document-targeting (else a target-changed error). The worker SHALL make the same checks again in its first Safari block, before it raises the window, activates Safari or touches the page, and SHALL also check there that the window is open. It gets what the URL check needs as data and not as script text: the flag, its pattern and the address that the resolution read. Its answer SHALL be the one that the AppleScript of the other steps gives for the same page. The worker reads the page's URL once in that block, and the value it read is both the one the check is made on and the one every later check compares with. A check that fails in that block is reported as document-targeting, "Window-level commands act on the window they resolved", says: a document-not-found error, or the target-changed error of a check that failed after the tab script. Nothing was clicked, raised or opened then. A pattern of more than 65,536 bytes that would have to be compared SHALL be refused before a tab is switched.

Before the click, before the "Edit" menu is opened and before the button of the dialog is pressed, the worker SHALL check that the window is still open and in front, that its current tab is the same one and still shows that URL, compared with regard to case, that the file field is still the same one in the same document, that Safari is the frontmost application, that the clipboard still holds what the command put there, and that there is time left. While the "Edit" menu is open Safari answers nothing, so before "Paste" is pressed the worker SHALL check only that Safari is the frontmost application, that the window in front is still that window, known by its id, with one dialog, the clipboard and the time. The title of the window SHALL count at no step, because a page may change it. When one of these fails the worker SHALL stop and do nothing further, except to close the menu that it opened; this is the script's own error, not a document-not-found error, and the page is asked first ("Upload file via file dialog").

The `upload` command SHALL NOT reject `--url`, `--tab`, or `--document` at validation time when `--native` or `--allow-hid` is also specified.

#### Scenario: upload --native --url resolves to target window

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/`
- **AND** user runs `safari-browser upload --native "input[type=file]" "/tmp/audio.mp3" --url plaud`
- **THEN** the system SHALL resolve `--url plaud` to the plaud window index
- **AND** SHALL raise the plaud window to the front
- **AND** SHALL choose the file in the file dialog of that window

#### Scenario: upload --native --url fails for non-matching pattern

- **WHEN** Safari has no window whose URL contains `xyz`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url xyz`
- **THEN** the system SHALL throw `documentNotFound` with `pattern: "xyz"` and the available document URLs
- **AND** SHALL NOT open a file dialog or change the clipboard

#### Scenario: upload --native --url fails for ambiguous pattern

- **WHEN** Safari has two plaud windows with URLs `https://web.plaud.ai/file/a` and `https://web.plaud.ai/file/b`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL throw `ambiguousWindowMatch` listing both matches
- **AND** SHALL NOT open a file dialog or change the clipboard

#### Scenario: native upload names the window by its id in every step

- **WHEN** user runs `safari-browser upload --native "input[type=file]" /tmp/f.txt --window 2` and window 2 has id 5822 when the command starts
- **THEN** the read that checks the target and the script of the worker name `window id 5822`
- **AND** no AppleScript sent after the id was read names `window 2`

##### Example: native upload by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Steps after the resolution |
| --- | --- |
| `upload --native "input" f.txt --window 2` | read on `document of window id 5822`; the worker holds `window id 5822`, checks no tab and compares no address |
| `upload --native "input" f.txt --url work.example/a2` | one AppleScript checks the URL of `tab 2 of window id 5822` and makes it current; read in tab 2 of window id 5822 while it is the current tab; the worker checks that tab again (the window is open; the tab is there; it is current; its URL, read once, passes the URL check), then raises the window; it makes no tab current |
| `upload --native "input" f.txt --url work.example/a1` | one AppleScript checks the URL of `tab 1 of window id 5822`, and no tab is made current; read in tab 1 while it is the current tab |
| `upload --native "input" f.txt --url work.example/a2`, when tab 1 is made current again before the read | the upload stops with a target-changed error that says the tab had been made current; no worker runs |
| `upload --native "input" f.txt --url work.example/a2`, when tab 2 shows another URL before the read | the upload stops at the read with that target-changed error; no worker runs |
| `upload --native "input" f.txt --url-regex 'a2$'`, when tab 2 shows `https://work.example/x/a2` (which the pattern still matches) before the read or before the worker | the upload stops with that target-changed error: for a regular expression the URL is compared with the one the resolution read |
| `upload --native "input" f.txt --url work.example/a2`, when the worker finds tab 2 showing `https://work.example/a2#next` | it goes on |
| `upload --native "input" f.txt --url work.example/a2 --first-match`, when the worker finds tab 2 showing `https://work.example/a2#next` | the target-changed error; nothing is raised |
| `upload --native "input" f.txt --url work.example --first-match`, when tab 1 closes after the resolution and `https://work.example/a2` takes its position | the tab script stops the upload; no tab is made current |
| `upload --native "input" f.txt --window-id 5822 --tab-in-window 2`, when tab 2 is closed before the read | the upload stops at the read with a document-not-found error whose pattern is `window id 5822 tab 2` |
| `upload --native "input" f.txt` | the worker holds `window id 4711`, which is in front |

#### Scenario: The page changes before the file dialog opens

- **WHEN** the page, the tab or the window of a native upload is another one when the worker starts than the one that was found
- **THEN** the worker stops, and nothing is raised, clicked or opened

##### Example: nothing is raised

| When the worker looks, for tab 2 of a window that was found by its URL | It ends with error number |
| --- | --- |
| the window is gone | 9002 |
| the window has one tab | 9003 |
| tab 1 is current | 9001 |
| tab 2 shows another page | 9001 |

##### Example: the comparison of the worker

- **GIVEN** each URL flag, with and without `--first-match`, and a window with and without an id, and addresses with and without a part behind `#`, with other letter case, with another query, and of more than 2,000 characters
- **WHEN** the worker and the AppleScript of the tab switch compare the same page
- **THEN** both give the same answer

##### Example: the error

- **GIVEN** a worker that ended with 9001, 9002, 9003, or an error of System Events
- **WHEN** the command words it
- **THEN** it is the target-changed error of a check after the tab script, the document-not-found error, the same, or that error as it is

#### Scenario: The window or the tab is gone before the file dialog opens

- **WHEN** the window of a native upload has closed when the worker starts, or has no tab any more at the position that was found
- **THEN** the command fails with the document-not-found error, and nothing was raised, clicked or opened

#### Scenario: Native upload holds one window

- **WHEN** the order of the windows changes after the window of a native upload was found, with or without `--profile`
- **THEN** every later step is for the window that was found

##### Example: the order of the windows changes

- **GIVEN** window id 41 of the profile `Personal` in front and window id 42 of the profile `Work` behind it, and an order that changes after each step
- **WHEN** a file is uploaded with `--profile Work`, alone, with `--url` or with `--window 1`
- **THEN** the worker is for window id 42

##### Example: Safari does not say which window it is

- **GIVEN** a Safari that gives no id for window 2
- **WHEN** a file is uploaded with `--window 2`
- **THEN** no tab is switched and no file dialog opened, and the error names `--window-id`; when there is no window 2, the error says that

### Requirement: Native upload waits only on proven pending selection

The native selection reader SHALL distinguish MATCH, PENDING and UNAVAILABLE. PENDING SHALL require a supported native file view whose required bounded structure and selection-collection reads all succeed, at least one successful bounded selected-rows or selected-children collection read, and zero entries across those collections, followed by the existing owner and deadline checks. Missing or unreadable required attributes, selected groups without valid leaf evidence, different files, ambiguous selections, unsupported structure and exceeded bounds SHALL remain UNAVAILABLE, SHALL never lead to a confirmation, and SHALL stop the transaction when they last for 3 seconds before the first MATCH, or are the answer of the read before the press, while delivery remains unverified: the file dialog goes to the folder of the file and builds its list anew after Paste, and in that moment its selection cannot be read or is still the old one. An explicitly empty readable selection SHALL NOT be treated as evidence of a selected file.

After Paste, the command SHALL inspect its completion receipt or selected path immediately without an unconditional settle delay. It SHALL wait only for a proven PENDING selection, for an UNAVAILABLE one for at most 3 seconds without a PENDING one between, or for its existing PENDING completion receipt after the chooser disappears. Each observation SHALL preserve the original ownership, clipboard and monotonic deadline guards. Each wait SHALL request at most 100 ms and at most the original remaining time. The command SHALL NOT reset the deadline or repeat Paste, menu cancellation or confirmation while waiting. The immediate MATCH path SHALL reuse its first selected-path read and SHALL retain the second read before confirmation. Observed delivery SHALL enter the existing read-only completion phase.

#### Scenario: Immediate selected path or completed delivery

- **WHEN** the first post-Paste observation returns MATCH or a valid completed receipt
- **THEN** the command SHALL continue without a fixed settle sleep
- **AND** completed delivery SHALL NOT authorize another confirmation

#### Scenario: Empty readable selection becomes ready

- **WHEN** a supported view has an empty readable selection, later returns MATCH, and all ownership guards remain valid
- **THEN** the command SHALL perform bounded read-only rechecks using the original deadline and SHALL NOT repeat Paste

#### Scenario: Unknown evidence is not pending

- **WHEN** a selection read fails, exceeds a bound, encounters a selected group without a valid leaf, or observes a different or ambiguous file and no valid completion receipt has been observed
- **THEN** the command SHALL press nothing, and SHALL fail when that has lasted for 3 seconds before the first MATCH, or with the timeout when the original deadline comes first, rather than converting UNAVAILABLE to PENDING

#### Scenario: The selection is unclear for a moment

- **WHEN** the selection is UNAVAILABLE right after Paste and MATCH less than 3 seconds later, and all ownership guards remain valid
- **THEN** the command SHALL go on, with the second read before the confirmation as for any other MATCH, and SHALL NOT repeat Paste

##### Example: what follows from the answers

| Answers, one after another | The command |
| -------------------------- | ----------- |
| UNAVAILABLE, MATCH, and MATCH before the press | presses the button |
| UNAVAILABLE for 3 seconds | fails; nothing was pressed |
| MATCH, and UNAVAILABLE before the press | fails; nothing was pressed |

#### Scenario: Deadline or ownership expires while pending

- **WHEN** pending persists until the original deadline or the window, page, foreground or clipboard ownership changes
- **THEN** the command SHALL stop without another file action
- **AND** it SHALL succeed only when the last question to the page finds the delivery

#### Scenario: Selection changes before confirmation

- **WHEN** an earlier MATCH is followed by a nonmatching second selected-path read or a failed final ownership guard
- **THEN** the command SHALL refuse confirmation

### Requirement: Native upload proves the selected path before confirmation

The native upload flow SHALL obtain bounded read-only native AX evidence for the exact requested regular-file path before dispatching its named initial confirmation. It SHALL bind the Safari CGWindowID, unique open-panel, explicit selected leaf and resolved file URL. It SHALL support the measured column, list and icon views, enforce time/node/depth/array limits, and reject missing, ambiguous, mismatched or unknown evidence without confirmation or HID fallback. Every authorization read, including the last selected-path read before confirmation, SHALL be followed by full window, tab, page, input, foreground, panel, clipboard and deadline checks unless a verified delivery receipt has moved the transaction into read-only completion. The last selected-path read and the checks after it SHALL NOT be older than two seconds when the button is pressed, which is looked at after the button was found, and the same holds for the checks before Paste. When they are older, when the last selected-path read got no answer in its 0.8 seconds, or when the button could not be read for the press, all of them SHALL be made again, five times in all, and after that the flow SHALL stop. Observed delivery SHALL enter a read-only completion phase without another confirmation.

#### Scenario: Selected file in a supported view

- **WHEN** a single explicitly selected leaf in ColumnView, ListView or IconView has a file-reference URL resolving to the requested hidden Unicode file
- **THEN** the flow SHALL permit at most one named confirmation after rechecking owner, deadline and clipboard

#### Scenario: Incomplete or conflicting selection evidence

- **WHEN** the AX traversal exceeds a bound, observes an unsupported view, multiple selections or a different file, for 3 seconds after Paste or in the last read before the press, or the window or the clipboard changed
- **THEN** the flow SHALL fail without dispatching confirmation

#### Scenario: Safari stops for a moment in the last check

- **WHEN** Safari answers the last questions before Paste or before the press so slowly that the first answer is older than two seconds, or gives no answer to the last look at the selection or at the button
- **THEN** all of them SHALL be asked again before anything is pasted or pressed

##### Example: another file in that time

- **GIVEN** the selected file was read, and Safari stops for 2.5 seconds after that
- **WHEN** the person has chosen another file by then
- **THEN** the second read finds it, and nothing is pressed

#### Scenario: Paste already delivered the file

- **WHEN** the trusted input/change snapshot records delivery before the named confirmation
- **THEN** the flow SHALL perform only read-only completion checks and SHALL NOT confirm again

### Requirement: Native upload rechecks delivery after final selection evidence

After the final native selected-path read, the command SHALL recheck completion ownership and read the transaction receipt before authorizing confirmation. A verified receipt SHALL enter read-only completion without another confirmation or confirmation announcement, including when the delivered input has been consumed, its same-document URL changed, or the former selected-path observation is no longer available. Explicit request-owner, deadline, clipboard or unknown protocol failures SHALL stop every further file action; when a receipt is available by then, the upload SHALL be reported as the success that it is ("Upload file via file dialog"). A pending receipt SHALL require full post-read ownership validation before confirmation. Any other receipt status or failed guard SHALL stop without a file action. This requirement SHALL NOT imply an atomic OS transaction.

#### Scenario: Owner changes during the final read

- **WHEN** tab, page, input or front-window ownership changes during the second selected-path read and delivery remains pending
- **THEN** post-read validation SHALL refuse confirmation

#### Scenario: Delivery arrives during the final read

- **WHEN** the final selected-path read is followed by a valid receipt and the page consumes its input or changes its same-document URL
- **THEN** the command SHALL skip confirmation and retain the existing read-only completion checks

#### Scenario: Late delivery metadata is invalid

- **WHEN** the post-read receipt reports a metadata mismatch
- **THEN** the command SHALL fail without confirmation

#### Scenario: Delivery outlives the selected-path observation

- **WHEN** the final native read reports PENDING or UNAVAILABLE but completion ownership is intact and the fresh private receipt verifies delivery
- **THEN** the command SHALL enter read-only completion without confirmation
- **AND** a pending receipt instead SHALL fail without restarting selection waits, unless the native read got no answer in its time: then the last checks SHALL be made again, five times in all
