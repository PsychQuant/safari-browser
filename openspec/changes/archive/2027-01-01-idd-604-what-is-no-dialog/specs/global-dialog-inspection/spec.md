## ADDED Requirements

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

## MODIFIED Requirements

### Requirement: Complete global scanner
A global answer of none or one SHALL cover the windows that Accessibility lists, which are those of the Spaces that are shown now ("A window in another Space"), and SHALL require complete enumeration of them, valid unique window IDs, complete native-tree traversal and complete candidate details. Read failures, deadlines, and depth/node/window truncation SHALL remain incomplete. WebArea subtrees SHALL be excluded from native dialog discovery and details. Multiple known candidates, including nested native dialog roots, SHALL remain ambiguous without combining their controls. Native dialog subroles on a window root SHALL be recognized, unless the window is the Caps Lock indicator of macOS ("The Caps Lock indicator", #604) or a browser window: one of its direct children is a toolbar (role `AXToolbar`) or a tab bar (role `AXOpaqueProviderGroup` with subrole `AXOpaqueProviderList`), and nothing else makes it one (#333). A browser window SHALL be walked like any other window, so that a sheet or a dialog inside it is found. The role, the subrole and the list of children of a node SHALL be read once in a scan, in however many windows it is listed and a failed read included, so that the walk and the details go by what the window was judged by. Judging a window SHALL take at most half of the time that is left, so that a child that does not answer leaves time to find a sheet; a dialog window whose list of children, or one of whose children, needs longer than that to answer is therefore reported as incomplete, although it could have been read. A direct child of a listed window whose role is `AXToolbar` SHALL NOT itself be a dialog, whatever subrole it reports, also when that cannot be read, and whether or not the window reports one; what is below it SHALL be walked, unless the window itself stays a candidate, whose answer is then incomplete. When no direct child is found to be a toolbar or a tab bar and one of them, or the list of them, cannot be read, the window SHALL stay a candidate, the answer SHALL be incomplete, and nothing of a child that could not be read, or of a toolbar or a tab bar found later among the children that were not judged, SHALL be in the candidate. The answer SHALL be incomplete also when the children that were not judged are read afterwards. Repeated nodes and cycles SHALL remain incomplete without inventing additional candidates. The look that shares its time between the windows ("Shared bounded worker") is an exception: it reads each window by itself, and some of them twice, so there both hold within one read of one window, and a node that two windows list makes the answer incomplete only when it is a dialog. In that look a window in which either of the two reads finds a toolbar or a tab bar is no candidate. Unsupported or absent optional text/title attributes SHALL remain absent rather than count as failed reads; unnamed buttons SHALL be omitted from both the title and element lists. Unknown text-area editability SHALL remain incomplete. When the scan of `dialog list` is incomplete, also when it saw several dialogs, the command SHALL look once more in the same scope, with a share of the time for each window, SHALL print each dialog that was seen with the id of its window, SHALL say that it may be one, that the inspection is incomplete and that no button can be pressed before one is complete, and SHALL end with the error of an incomplete inspection, also when the second look is complete (#359). Without a scope the text and the buttons of several dialogs SHALL NOT be printed, as in the error about several dialogs, nor those of a dialog that is a listed window itself, which can be a page window whose toolbar could not be read. The error of an incomplete inspection SHALL name the windows of which something could not be read, as far as their ids are known, eight at most and then how many more (#386); that of the read just before a press names none. `dialog dismiss` SHALL NOT look a second time, and SHALL press nothing.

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
