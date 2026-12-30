## ADDED Requirements

### Requirement: The panels that macOS draws for Safari

A dialog SHALL be read without the lists in it: a node below it with the role `AXOutline`, `AXTable`, `AXBrowser`, `AXList` or `AXGrid`, a closed list, SHALL NOT be entered, and leaving it out SHALL NOT make the look incomplete (#386). A panel that chooses or saves a file has the folders of the side bar and the files in such lists. Their names SHALL be in no message, neither that of `dialog list` and `dialog dismiss` nor the warning of another command, and a button in them is no button of the dialog.

The sheets of a window SHALL be looked at before its other children, because a page that waits for the answer to a sheet may not answer itself. What was read of the sheet is then reported also when the time ends in the page; the look stays incomplete, and nothing is pressed.

#### Scenario: A panel that chooses a file

- **WHEN** a window has a panel that chooses a file, with more folders and files than are looked at
- **THEN** the look is complete, and it has the text and the buttons of the panel only

##### Example: the panel that chooses a file

- **GIVEN** window 42 with a panel that says "Choose a file to upload", has 58 rows in its side bar, one with the button "退出", 80 files, and the buttons "取消" and "上傳"
- **WHEN** the scanner runs
- **THEN** the answer is one dialog with that text and the buttons "取消" and "上傳", and it is complete, whichever of the five roles the lists have

##### Example: the warning of a command

- **GIVEN** the same window
- **WHEN** another command looks for a dialog in it
- **THEN** its warning has the same text and the same two buttons

#### Scenario: A sheet over a page that does not answer

- **WHEN** the page of a window takes all the time of the look
- **THEN** the sheet of the window was read before

##### Example: what is seen of it

- **GIVEN** the same window, and a page part that does not answer
- **WHEN** the scanner runs
- **THEN** the look is incomplete, and the panel with its text and its two buttons is among what was seen

## MODIFIED Requirements

### Requirement: The button that cancels a dialog
`dialog dismiss` SHALL take either `--button` with a title or `--cancel`, and exactly one of them. `--cancel` SHALL press only the element that the dialog itself names as the button that cancels it (`AXCancelButton`), when its role is that of a button. A panel that chooses or saves a file, which is a dialog with the identifier `open-panel` or `save-panel`, names none: there it SHALL be the one button that is listed and has the identifier `CancelButton`, and none when two have it (#386). When there is none, or it cannot be read, nothing SHALL be pressed and the error SHALL say so (#339). It SHALL hold to every condition of a named button: a complete inspection before the press and at it, one dialog, the same window, text and buttons, and the expectations that were given. It SHALL also press only when the dialog at the press is the same one as before, and not only one with the same words, because two panels without text and buttons read alike: the elements themselves are compared, and a caller can compare them and not use them for anything else. There SHALL be no option that presses the default button. A failure to read the button that cancels, or a read of it that does not answer, SHALL NOT make an inspection incomplete, and SHALL NOT keep a named button from being pressed: each of these reads SHALL take at most 100 ms and a quarter of the time that is left. The listing SHALL name the button that cancels, its title when it has one, and the command, when it is not one of the buttons that are listed; otherwise it SHALL print what it prints without it.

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
- **AND** `--cancel` presses nothing in a dialog with another identifier, with two such buttons, or when an identifier cannot be read, and `--button` works all the same

##### Example: one of the two options

- **WHEN** neither `--button` nor `--cancel` is given, or both
- **THEN** the arguments are refused, and nothing is looked at
