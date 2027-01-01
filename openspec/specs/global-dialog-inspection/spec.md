# global-dialog-inspection Specification

## Purpose

TBD - created by archiving change 'bounded-dialog-scan'. Update Purpose after archive.

## Requirements

### Requirement: Shared bounded worker
Global dialog reads SHALL wait at most 800 ms for inspection and SHALL share one in-flight AX worker allowance with the existing 95 ms entry probes. A busy allowance SHALL return unknown without queueing. The one exception is the look that shares its time between the windows: after a timeout, of the requirement "A dialog in another window after a timeout" in `blocking-dialog-probe`, and in `dialog list` after an inspection that was not complete (#359). It waits for the allowance within its 800 ms, and it reads a window that it could not read whole a second time. Late results SHALL remain isolated from subsequent calls.

No executable check: the exception points at the other requirement, whose examples test the wait and the second reading; that of `dialog list` is the same look, and is tested in "Complete global scanner".

#### Scenario: A provider remains blocked
- **WHEN** an AX read exceeds the global deadline and a second global or entry probe arrives
- **THEN** the first caller returns incomplete within its waiting budget and the second returns unknown without creating another worker.

---
### Requirement: Complete global scanner
A global answer of none or one SHALL cover the windows that Accessibility lists, which are those of the Spaces that are shown now ("A window in another Space"), and SHALL require complete enumeration of them, valid unique window IDs, complete native-tree traversal and complete candidate details. Read failures, deadlines, and depth/node/window truncation SHALL remain incomplete. WebArea subtrees SHALL be excluded from native dialog discovery and details. Multiple known candidates, including nested native dialog roots, SHALL remain ambiguous without combining their controls. Native dialog subroles on a window root SHALL be recognized, unless the window is the Caps Lock indicator of macOS ("The Caps Lock indicator", #604) or a browser window: one of its direct children is a toolbar (role `AXToolbar`) or a tab bar (role `AXOpaqueProviderGroup` with subrole `AXOpaqueProviderList`), and nothing else makes it one (#333). A browser window SHALL be walked like any other window, so that a sheet or a dialog inside it is found. The role, the subrole and the list of children of a node SHALL be read once in a scan, in however many windows it is listed and a failed read included, so that the walk and the details go by what the window was judged by. Judging a window SHALL take at most half of the time that is left, so that a child that does not answer leaves time to find a sheet; a dialog window whose list of children, or one of whose children, needs longer than that to answer is therefore reported as incomplete, although it could have been read. A direct child of a listed window whose role is `AXToolbar` SHALL NOT itself be a dialog, whatever subrole it reports, also when that cannot be read, and whether or not the window reports one; what is below it SHALL be walked, unless the window itself stays a candidate, whose answer is then incomplete. When no direct child is found to be a toolbar or a tab bar and one of them, or the list of them, cannot be read, the window SHALL stay a candidate, the answer SHALL be incomplete, and nothing of a child that could not be read, or of a toolbar or a tab bar found later among the children that were not judged, SHALL be in the candidate. The answer SHALL be incomplete also when the children that were not judged are read afterwards. Repeated nodes and cycles SHALL remain incomplete without inventing additional candidates. The look that shares its time between the windows ("Shared bounded worker") is an exception: it reads each window by itself, and some of them twice, so there both hold within one read of one window, and a node that two windows list makes the answer incomplete only when it is a dialog. In that look a window in which either of the two reads finds a toolbar or a tab bar is no candidate. Unsupported or absent optional text/title attributes SHALL remain absent rather than count as failed reads; unnamed buttons SHALL be omitted from both the title and element lists. Unknown text-area editability SHALL remain incomplete. When the scan of `dialog list` is incomplete, also when it saw several dialogs, the command SHALL look once more in the same scope, with a share of the time for each window, SHALL print each dialog that was seen with the id of its window, SHALL say that it may be one, that the inspection is incomplete and that no button can be pressed before one is complete, and SHALL end with the error of an incomplete inspection, also when the second look is complete (#359). Without a scope the text and the buttons of several dialogs SHALL NOT be printed, as in the error about several dialogs, nor those of a dialog that is a listed window itself, which can be a page window whose toolbar could not be read. The error of an incomplete inspection SHALL name the windows of which something could not be read, as far as their ids are known, eight at most and then how many more (#386); that of the read just before a press names none. `dialog dismiss` SHALL press nothing then, and SHALL NOT look a second time, except with a scope and only for the id of a dialog that is a window of its own (`scoped-dialog-inspection`, #600).

#### Scenario: Fifteen readable windows
- **WHEN** fifteen readable windows contain no native dialog
- **THEN** dialog list returns the existing no-dialog message within one second.

#### Scenario: A late window cannot be read
- **WHEN** fourteen windows are clear and the fifteenth fails to respond
- **THEN** dialog list exits nonzero with an incomplete-inspection diagnostic rather than reporting no dialog.

##### Example: a dialog in the window before it

- **GIVEN** window 42 with a confirm that says "Source Body" and has "Cancel" and "Continue", and window 99, which cannot be read
- **WHEN** `dialog list` runs, and then `dialog dismiss --button Continue`
- **THEN** the first prints that a dialog may be present and that the inspection is incomplete, the text, the buttons, window 42 and `safari-browser dialog list --window-id 42`, and fails with an error that names window 99
- **AND** the second presses nothing and fails with the same error

##### Example: a window that takes all the time

- **GIVEN** window 99 first, whose role takes all the time that it is given, and window 42 with the confirm behind it
- **WHEN** `dialog list` runs, without a scope and with a profile that has both windows
- **THEN** the confirm in window 42 is printed

##### Example: the windows that are looked at

- **GIVEN** the confirm in window 42 and a sheet in window 99
- **WHEN** the look that shares the time is confined to window 42, to 99, to 42 and a window that is not there, and to none
- **THEN** it sees that of 42, that of 99, is incomplete, and sees both

##### Example: several dialogs

| Scope | Printed for each |
| ----- | ---------------- |
| none | the window and the command that looks at it, no text and no buttons |
| profile Work | the text, the buttons, the window and the command |
| window 42, with one dialog | the text, the buttons and the window |

##### Example: a window that may be a page

- **GIVEN** window 42 with subrole `AXDialog`, a child that cannot be read and the text "Bank statements"
- **WHEN** `dialog list` runs, without a scope and with `--window-id 42`
- **THEN** only the second prints the text, and the first prints the window and the command that looks at it

#### Scenario: A complete native dialog
- **WHEN** one complete native dialog is present and all other windows are fully inspected
- **THEN** dialog list returns its source heading, readable body and button titles within one second.

#### Scenario: A web page window that reports a dialog subrole
- **WHEN** a window reports subrole `AXDialog` or `AXSystemDialog` and one of its direct children is a toolbar or a tab bar
- **THEN** the window itself is not a dialog, and what is inside it is inspected

##### Example: its toolbar has buttons
- **GIVEN** a window with subrole `AXDialog`, a toolbar with the button "Reload", a tab bar, and nothing else
- **WHEN** the scanner runs
- **THEN** the answer is none, and it is complete

##### Example: with a sheet
- **GIVEN** the same window with a sheet that says "Save as" and has the button "Cancel"
- **WHEN** the scanner runs
- **THEN** the answer is one dialog, "Save as", with the button "Cancel" only

---
### Requirement: Strict command integration
Dismissal SHALL synchronously re-inspect using the complete scanner in the original scope before invoking its existing decision callback. Without an explicit stable window scope, it SHALL retain complete global scanning and uniqueness. Only a complete single candidate SHALL authorize a press. The initial observation's stable window ID SHALL be checked again before decision or press callbacks, including unscoped commands. The pressed element SHALL come from the same ordered button snapshot used to decide its index. Session state and remaining deadline SHALL be checked before AXPress. An abandoned background inspection SHALL never perform a press.

#### Scenario: The second global scan is incomplete
- **WHEN** a prior unscoped list succeeded but the unscoped dismissal scan cannot inspect another window
- **THEN** no decision or press callback is invoked and dismissal reports incomplete inspection

#### Scenario: The chosen snapshot remains valid
- **WHEN** the complete re-read matches the original window ID, expected message and ordered titles
- **THEN** the existing named-button rule, or that of `--cancel`, selects the corresponding element from that same re-read, with existing uncertain-delivery errors preserved

#### Scenario: Identical content moves to another window
- **WHEN** the first scan finds window 42 and the second finds only window 99 with identical message and buttons
- **THEN** no decision or press callback is invoked

##### Example: the same words in window 99

- **GIVEN** a first scan that found "Source Body" in window 42
- **WHEN** the second scan finds "Source Body" with the same buttons in window 99
- **THEN** the press is refused and nothing is pressed

---
### Requirement: A panel that cannot be read
A sheet SHALL be reported as one in which nothing can be read when it has no child that could be read, no text and no button, when it answered that it names no button that cancels it, and there was time to look. The listing, complete or not, SHALL then say that it may be the panel that saves a file, that safari-browser cannot press or type in it, that the person has to answer it in Safari, and that cancelling can use up a download that the site offers only once; it SHALL say "may", because another panel can look the same, and SHALL NOT suggest naming a button (#358). A dialog that is not a sheet, or whose reading was cut short by the time, SHALL NOT be reported so. No key SHALL be sent to such a panel.

#### Scenario: A panel of which only the frame can be read
- **WHEN** the sheet of a window has nothing in it for other programs
- **THEN** the listing says what it may be and who has to answer it

##### Example: the panel that saves a file

- **GIVEN** window 42 with a sheet without children, text and buttons, alone and next to a window that cannot be read
- **WHEN** `dialog list` runs
- **THEN** it prints the note and neither `--button` nor `--cancel`, and it succeeds in the first case and fails in the second
- **AND** `dialog dismiss --cancel` presses nothing and fails with the same note

##### Example: what is not one

| What the window has | Is one |
| ------------------- | ------ |
| a sheet with nothing in it | yes |
| a dialog that is not a sheet, with nothing in it | no |
| a sheet with a group in it, also when the group cannot be read | no |
| a sheet that names a button that cancels it | no |
| a sheet of which it could not be read, or not in time, whether it names one | no |
| a sheet, when the time ended before it was looked into | no |

---
### Requirement: The button that cancels a dialog
`dialog dismiss` SHALL take either `--button` with a title or `--cancel`, and exactly one of them. `--cancel` SHALL press only the element that the dialog itself names as the button that cancels it (`AXCancelButton`), when its role is that of a button. A panel that chooses or saves a file names none: there it SHALL be the one button that is listed and has the identifier `CancelButton`, and none when two have it (#386). When there is none, or it cannot be read, nothing SHALL be pressed and the error SHALL say so (#339). It SHALL hold to every condition of a named button: a complete inspection before the press and at it, one dialog, the same window, text and buttons, and the expectations that were given. It SHALL also press only when the dialog at the press is the same one as before, and not only one with the same words, because two panels without text and buttons read alike: the elements themselves are compared, and a caller can compare them and not use them for anything else. There SHALL be no option that presses the default button. A failure to read the button that cancels, or a read of it that does not answer, SHALL NOT make an inspection incomplete, and SHALL NOT keep a named button from being pressed: each of these reads SHALL take at most 100 ms and a quarter of the time that is left. The listing SHALL name the button that cancels, its title when it has one, and the command, when it is not one of the buttons that are listed; otherwise it SHALL print what it prints without it.

#### Scenario: The button that cancels
- **WHEN** `dialog dismiss --cancel` runs
- **THEN** the button that the dialog names is pressed, or none

##### Example: a panel that shows no buttons

- **GIVEN** window 42 with a sheet without children that names a button "取消"
- **WHEN** `dialog list --window-id 42`, `dialog dismiss --cancel` and `dialog dismiss --button 取消` run
- **THEN** the listing names the button and ends with `safari-browser dialog dismiss --window-id 42 --cancel`, the second presses it, and the third finds no button of that name

##### Example: one of the buttons that are listed

- **GIVEN** a confirm that names its listed button "Cancel" as cancelling it
- **WHEN** `dialog list` and `dialog dismiss --cancel` run
- **THEN** the listing is the same as without that, and "Cancel" is pressed
- **AND** when that button has no title, the listing names it and `--cancel` after the other buttons

##### Example: nothing is pressed

| Case | Pressed |
| ---- | ------- |
| the dialog names none, or it cannot be read | nothing |
| at the press it is another panel that reads the same | nothing |
| at the press it is the same panel with another text | nothing |
| at the press the button is gone, has another title or is no button | nothing |
| a window next to it cannot be read, before the press or at it | nothing |

##### Example: a panel that chooses or saves a file

- **GIVEN** window 42 with a file chooser whose buttons are "取消", with the identifier `CancelButton`, and "上傳"
- **WHEN** `dialog dismiss --cancel` or `dialog dismiss --button 取消` runs
- **THEN** "取消" is pressed, and the same holds for a save panel
- **AND** `--cancel` presses nothing in a dialog with another identifier, with two such buttons, or when an identifier cannot be read

##### Example: one of the two options

- **WHEN** neither `--button` nor `--cancel` is given, or both
- **THEN** the arguments are refused, and nothing is looked at

---
### Requirement: The panels that macOS draws for Safari

A dialog with the identifier `open-panel`, `save-panel` or `PDPrintPanel`, a closed list, is a panel that macOS draws for Safari: it chooses a file, saves one, or prints (#386). That holds for a sheet and for a window of its own.

A panel that chooses or saves a file SHALL be read without the lists in it: a node with the role `AXOutline`, `AXTable`, `AXBrowser`, `AXList` or `AXGrid`, a closed list, SHALL NOT be entered, and leaving it out SHALL NOT make the look incomplete. Of its text and buttons only what is at most two levels below the panel SHALL be read. So the names of folders and files SHALL be in no message, neither that of `dialog list` and `dialog dismiss` nor the warning of another command. A list in any other dialog SHALL be read as before, because it can be what the dialog asks about. When the identifier of a dialog cannot be read, the look SHALL be incomplete, and what was seen of it, in the listing as in the warning of another command, SHALL be as for such a panel.

`dialog dismiss` SHALL press only the button that cancels a panel, whether it was asked for by `--cancel` or by its title, and only when the panel at the press is the same one as before and not only one with the same words. For any other button nothing SHALL be pressed, and the error SHALL say that safari-browser does not see which file is selected, the name, the folder and the printer, and that the person has to press it. The listing of a panel SHALL say the same and that what is behind the panel was not looked at, and SHALL name `--cancel` alone, and for the panel that prints also `dialog save-pdf` (`print-panel-pdf`). When the button that cancels it is not known, the listing and the error SHALL say that the person has to answer it, and SHALL name neither option; a panel in which nothing can be read keeps the note of the requirement "A panel that cannot be read".

The sheets of a window SHALL be looked at before its other children, by the scanner and by the look of each command, because a page that waits for the answer to a sheet may not answer itself. At most a quarter of the time SHALL go to finding them. What was read of the sheet is then reported also when the time ends in the page; the look stays incomplete, and nothing is pressed.

When one of the three panels is a sheet of the window and was read whole, the scanner SHALL NOT ask anything below the other children of the window: the panel has to be answered before what is behind it, and while Safari prints the page does not answer at all. The children of the window themselves SHALL still be looked at, so that a second sheet is found, and one of them that does not say its role SHALL leave the look incomplete. This holds for no other sheet, and for no panel that was read in part. A dialog further down in the window is then not found until the panel is answered; the look after the press finds it.

The panel that saves a PDF is a sheet of the panel that prints, which takes no answer before that one is gone (#302). When the panel that prints has exactly one sheet and that one has the identifier `save-panel`, that sheet SHALL be the dialog of the window, with its own text, buttons and button that cancels, and the panel below it SHALL be neither reported nor read. The warning of another command SHALL do the same, so that it names no folder or file. With more than one sheet, any other sheet or one that cannot be read, and for a sheet in any other dialog, the look SHALL be as for any dialog in another one.

#### Scenario: A panel that chooses a file

- **WHEN** a window has a panel that chooses a file, with more folders and files than are looked at
- **THEN** the look is complete, and it has the text and the buttons of the panel only

##### Example: the panel that chooses a file

- **GIVEN** window 42 with a panel that says "Choose a file to upload", has 58 rows in its side bar, 80 files, a list with the button "退出", a preview that says "private.pdf", and the buttons "取消" and "上傳"
- **WHEN** the scanner runs
- **THEN** the answer is one dialog with that text and the buttons "取消" and "上傳", and it is complete, whichever of the five roles the lists have
- **AND** in a dialog with another identifier, or with none, the same lists are read, so the look is incomplete, and with a short list it has the text and the button of the list

##### Example: one that may be a panel

- **GIVEN** the same panel, with a button "Thesis of mine" three levels below it, and an identifier that can or cannot be read
- **WHEN** `dialog list --window-id 42` prints what it saw
- **THEN** it has that text and the buttons "取消" and "上傳", and no name of a folder or a file, in both cases

##### Example: any other dialog in the warning

- **GIVEN** a sheet that is no panel, with a group that does not say its role, and in it "Sure?" and "OK"
- **WHEN** another command looks for a dialog
- **THEN** its warning has "Sure?" and "OK"

##### Example: the warning of a command

- **GIVEN** the same window
- **WHEN** another command looks for a dialog in it, also when the identifier of the panel or the role of its list cannot be read
- **THEN** its warning has the same text and the same two buttons

#### Scenario: A button of a panel that does something

- **WHEN** a button other than the one that cancels is asked for
- **THEN** nothing is pressed

##### Example: a button that is refused

| Panel | `dialog dismiss --button` | Result |
| ----- | ------------------------- | ------ |
| chooses a file, "取消" and "上傳" | 上傳 | nothing is pressed |
| saves a file, the same buttons | 上傳 | nothing is pressed |
| prints, "取消" and "列印" | 列印 | nothing is pressed |
| chooses a file, and which button cancels is not known | 取消 | nothing is pressed |
| chooses a file; at the press it is another panel with the same words | 取消 | nothing is pressed |

##### Example: the button that cancels is not known

- **GIVEN** a panel that chooses a file whose button "取消" has no identifier, or a panel that saves a file of which only the frame can be read
- **WHEN** `dialog list` or `dialog dismiss --cancel` runs, or the button is not known any more at the press
- **THEN** nothing is pressed, and the text says that the person has to answer it, without `--cancel` and `--button`

##### Example: a panel that is a window of its own

- **GIVEN** a window that is a dialog and has one of the three identifiers
- **WHEN** its button "上傳" is asked for
- **THEN** nothing is pressed, and its lists are left out as in a sheet

##### Example: what the listing says

- **WHEN** `dialog list --window-id 42` shows a panel that chooses a file, or one that prints
- **THEN** it says what is not shown, and ends with `safari-browser dialog dismiss --window-id 42 --cancel`, without `--button`

#### Scenario: A sheet over a page that does not answer

- **WHEN** the page of a window takes all the time of the look
- **THEN** the sheet of the window was read before

##### Example: what is seen of it

- **GIVEN** the same window, and a page part in front of the panel or behind it that does not say its role or its subrole
- **WHEN** the scanner runs
- **THEN** the look is incomplete, and the panel with its text and its two buttons is among what was seen

##### Example: the time for finding sheets

- **GIVEN** a window with 100 children that do not answer, and 0.8 seconds
- **WHEN** the sheets are looked for
- **THEN** each child gets at most a sixteenth of the time, and all of them together a quarter

##### Example: a panel that is read whole

| Sheet of the window | Behind it | Look |
| ------------------- | --------- | ---- |
| the panel that prints, or the one that chooses a file | a page, below a child of the window, that does not answer | complete, one dialog, and "取消" cancels it |
| a sheet with another identifier | the same page | incomplete |
| the panel that prints, of which one node cannot be read | the same page | incomplete |
| the panel that prints | a child of the window that does not answer | incomplete |
| the panel that prints, and a second sheet | the same page | two dialogs |

##### Example: the warning

- **GIVEN** the same window, and a page part that does not say its subrole
- **WHEN** another command looks for a dialog in it
- **THEN** it warns of the panel

#### Scenario: A panel that saves over the one that prints

- **WHEN** the panel that prints has the panel that saves a PDF as its sheet
- **THEN** the panel that saves is the one that is listed and cancelled, and after it the one that prints

##### Example: list and cancel

- **GIVEN** window 42 with the panel that prints, and over it a panel that saves with folders and files in it
- **WHEN** it is scanned, and another command looks for a dialog in it
- **THEN** both find one dialog, with the buttons of the panel that saves and no name of a folder or file, and `--cancel` presses "取消" in that panel
- **AND** with two sheets over the panel that prints, another one such as an alert, or one that cannot be read, nothing can be pressed

---
### Requirement: A tab that shows a PDF

A tab that shows a PDF has no web area for Accessibility. Safari puts the document into a group with role `AXGroup` and subrole `AXPDFPluginSubrole` (measured on macOS 27.4, #345), and its text is deeper than the scan goes. The scan SHALL treat that group like a web area: it SHALL NOT look into it, SHALL NOT take anything in it for a dialog, and SHALL NOT be incomplete because of it. A group without exactly that role and subrole is native UI and SHALL be walked.

#### Scenario: A tab that shows a PDF

- **WHEN** the current tab of a window shows a PDF, and nothing else keeps the window from being read
- **THEN** the window is read whole

##### Example: the document is not looked into

- **GIVEN** a window as Safari has it, with that group at level 5 and text of the document at level 9
- **WHEN** it is scanned
- **THEN** the answer is complete and has no dialog, also when a page of the document reports a dialog subrole
- **AND** a sheet over the window is found, with its button
- **AND** the same window without that subrole is incomplete

---
### Requirement: The Caps Lock indicator

While Caps Lock is on and the address field of Safari has the cursor, macOS shows an indicator in a small window. It belongs to Safari, and Accessibility reports it as a window with subrole `AXDialog` (measured on macOS 27.4, #604). The scan SHALL NOT take that window for a dialog, and SHALL count it as read. It SHALL know it by its content alone: exactly one child, with role `AXButton` and the identifier `Capslock`. This is the only such window; any other one with a dialog subrole, and one whose child cannot be read, SHALL be judged as before.

#### Scenario: The Caps Lock indicator

- **WHEN** the indicator is shown
- **THEN** `dialog list` finds no dialog when there is no other, and a real dialog stays the only one, so that `dialog dismiss` can press its button

##### Example: it is no dialog

- **GIVEN** the indicator is window 77, and window 42 has a confirm
- **WHEN** all windows are scanned
- **THEN** the answer is complete and has the confirm of window 42 alone
- **AND** when the child has another identifier, none or another role, or is not alone, window 77 is a dialog

---
### Requirement: A window in another Space

Accessibility lists only the windows of the Spaces that are shown now: a window in full screen is not listed while a desktop is shown, and the windows of the desktop are not listed while that one is shown (measured on macOS 27.4, #568). Such a window cannot be read. The error of an incomplete inspection SHALL say so, and so SHALL what is printed when no dialog was found. When a script did not answer, every listed window could be read and its own is not among them, the warning SHALL say that this window can be in a Space that is not shown now, also when another window has a dialog.

#### Scenario: A window in another Space

- **WHEN** window 71 is asked for, and Accessibility lists windows 202 and 303 only
- **THEN** no answer that there is no dialog is given for it
- **AND** without a scope the answer is about 202 and 303 only, and what is printed with it says so

##### Example: what is said

- **GIVEN** none of the listed windows has a dialog
- **WHEN** a script in window 71 did not answer
- **THEN** the warning says `not every Safari window could be read, and its own is not listed: it can be in a Space that is not shown now`
- **AND** the error of `dialog list --window-id 71` says that a window in a Space that is not shown cannot be read until that Space is shown
