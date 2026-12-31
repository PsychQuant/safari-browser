## ADDED Requirements

### Requirement: The panels that macOS draws for Safari

A dialog with the identifier `open-panel`, `save-panel` or `PDPrintPanel`, a closed list, is a panel that macOS draws for Safari: it chooses a file, saves one, or prints (#386). That holds for a sheet and for a window of its own.

A panel that chooses or saves a file SHALL be read without the lists in it: a node with the role `AXOutline`, `AXTable`, `AXBrowser`, `AXList` or `AXGrid`, a closed list, SHALL NOT be entered, and leaving it out SHALL NOT make the look incomplete. Of its text and buttons only what is at most two levels below the panel SHALL be read. So the names of folders and files SHALL be in no message, neither that of `dialog list` and `dialog dismiss` nor the warning of another command. A list in any other dialog SHALL be read as before, because it can be what the dialog asks about. When the identifier of a dialog cannot be read, the look SHALL be incomplete, and what was seen of it, in the listing as in the warning of another command, SHALL be as for such a panel.

Of a panel only the button that cancels it SHALL be pressed, whether it was asked for by `--cancel` or by its title, and only when the panel at the press is the same one as before and not only one with the same words. For any other button nothing SHALL be pressed, and the error SHALL say that safari-browser does not see which file is selected, the name, the folder and the printer, and that the person has to press it. The listing of a panel SHALL say the same and that what is behind the panel was not looked at, and SHALL name `--cancel` alone. When the button that cancels it is not known, the listing and the error SHALL say that the person has to answer it, and SHALL name neither option; a panel in which nothing can be read keeps the note of the requirement "A panel that cannot be read".

The sheets of a window SHALL be looked at before its other children, by the scanner and by the look of each command, because a page that waits for the answer to a sheet may not answer itself. At most a quarter of the time SHALL go to finding them. What was read of the sheet is then reported also when the time ends in the page; the look stays incomplete, and nothing is pressed.

When one of the three panels is a sheet of the window and was read whole, the scanner SHALL NOT ask anything below the other children of the window: the panel has to be answered before what is behind it, and while Safari prints the page does not answer at all. The children of the window themselves SHALL still be looked at, so that a second sheet is found, and one of them that does not say its role SHALL leave the look incomplete. This holds for no other sheet, and for no panel that was read in part. A dialog further down in the window is then not found until the panel is answered; the look after the press finds it.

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

## MODIFIED Requirements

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
