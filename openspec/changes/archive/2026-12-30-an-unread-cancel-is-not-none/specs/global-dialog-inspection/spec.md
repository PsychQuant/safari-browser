## MODIFIED Requirements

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

### Requirement: The button that cancels a dialog
`dialog dismiss` SHALL take either `--button` with a title or `--cancel`, and exactly one of them. `--cancel` SHALL press only the element that the dialog itself names as the button that cancels it (`AXCancelButton`), when its role is that of a button; when there is none, or it cannot be read, nothing SHALL be pressed and the error SHALL say so (#339). It SHALL hold to every condition of a named button: a complete inspection before the press and at it, one dialog, the same window, text and buttons, and the expectations that were given. It SHALL also press only when the dialog at the press is the same one as before, and not only one with the same words, because two panels without text and buttons read alike: the elements themselves are compared, and a caller can compare them and not use them for anything else. There SHALL be no option that presses the default button. A failure to read the button that cancels, or a read of it that does not answer, SHALL NOT make an inspection incomplete, and SHALL NOT keep a named button from being pressed: each of these reads SHALL take at most 100 ms and a quarter of the time that is left. The listing SHALL name the button that cancels, its title when it has one, and the command, when it is not one of the buttons that are listed; otherwise it SHALL print what it prints without it.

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

##### Example: one of the two options

- **WHEN** neither `--button` nor `--cancel` is given, or both
- **THEN** the arguments are refused, and nothing is looked at
