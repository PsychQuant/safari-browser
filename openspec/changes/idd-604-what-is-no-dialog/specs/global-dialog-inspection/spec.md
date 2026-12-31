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

Accessibility lists only the windows of the Spaces that are shown now: a window in full screen is not listed while a desktop is shown, and the windows of the desktop are not listed while that one is shown (measured on macOS 27.4, #568). Such a window cannot be read. The error of an incomplete inspection SHALL say so. When a script did not answer and its own window is not among those that are listed, the warning SHALL say that this window can be in a Space that is not shown now.

#### Scenario: A window in another Space

- **WHEN** window 71 is asked for, and Accessibility lists windows 202 and 303 only
- **THEN** no answer that there is no dialog is given for it

##### Example: what is said

- **GIVEN** none of the listed windows has a dialog
- **WHEN** a script in window 71 did not answer
- **THEN** the warning says `not every Safari window could be read (that one is not listed: it can be in a Space that is not shown now)`
- **AND** the error of `dialog list --window-id 71` says that a window in a Space that is not shown cannot be read until that Space is shown
