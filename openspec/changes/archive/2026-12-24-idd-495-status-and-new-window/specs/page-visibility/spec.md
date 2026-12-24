## MODIFIED Requirements

### Requirement: A new window in a profile is told by its id

`open <url> --new-window --profile P --allow-hid` SHALL press File > New Window > New P Window in Safari's menu, and open the URL in the window whose id was not there before and which belongs to P, once two listings in a row show it as the only one and no other was seen before it. When the id of a window that is already open cannot be read, nothing SHALL be pressed. The labels known are the English and the Traditional Chinese ones. When the menu or its item is not found, nothing SHALL be pressed. The windows SHALL NOT be listed again after 30 seconds; the wait ends as soon as the window is told. A listing that fails because the windows changed meanwhile, which the new window does itself, SHALL count as one that shows nothing, and the windows are listed again. When no new window of P is seen twice in a row within the 30 seconds, when there is more than one, when the id of a window of P cannot be read, or when the windows cannot be listed for another reason, the URL SHALL NOT be opened anywhere and the error SHALL say which of these it was. When none was seen twice, the error SHALL give the id of the window that was seen once, or else say how to list the window that may still open, and how to open the page in it. When the GUI session is locked or not available the command SHALL fail before it presses anything; it SHALL look once before it lists the windows and once more just before the press. The URL SHALL be given to the window as `open --new-window` gives it, not to the page that the window starts with: one without a scheme is not a path on that page's site. After that Safari SHALL be brought to the front, because a window that another app covers is hidden. A window of P that the user opens at that moment, while the menu opens none or its window is listed later, cannot be told from the command's own.

#### Scenario: A new window is opened in a profile

- **WHEN** the menu item was pressed and one new window of the profile appeared
- **THEN** the URL is opened in that window, by its id

##### Example: the new window gets the page

- **GIVEN** windows 101 (Work) and 102 (Home)
- **WHEN** the item is pressed for Work, and the windows 299 (Home) and 300 (Work) appear
- **THEN** the URL is opened in window 300

##### Example: a busy machine

- **GIVEN** a press for Work after which window 300 (Work) comes 20 seconds later
- **WHEN** it is seen twice
- **THEN** the URL is opened in window 300 less than a second after it came

##### Example: an address without a scheme

- **GIVEN** a press for Work, after which window 300 (Work) appears
- **WHEN** the address is `b.example/x`
- **THEN** it is set on the current tab of window 300, no JavaScript is run in the page the window starts with, and Safari is brought to the front after it

#### Scenario: The windows change while they are listed

- **WHEN** the new window comes while the windows are being listed, and that listing cannot be used
- **THEN** the windows are listed again, and the URL is opened in the new window once it is seen twice

##### Example: one listing that cannot be used

- **GIVEN** a press for Work, after which the first listing fails with the error -1719, or because one window was read twice
- **WHEN** the next two listings show window 300 (Work)
- **THEN** the URL is opened in window 300

#### Scenario: The new window cannot be told

- **WHEN** the item is not found, or not exactly one new window of the profile appears
- **THEN** the command fails and the URL is not opened

##### Example: no item, no window, two windows

- **GIVEN** a menu without an item for Work, a press after which only a Home window appears, and one after which two Work windows appear
- **WHEN** user runs the command for each
- **THEN** each fails with its own message, and no window is navigated

##### Example: a window that was seen once

- **GIVEN** a press for Work after which window 300 (Work) comes just before the 30 seconds end
- **WHEN** they end
- **THEN** the command fails, the URL is not opened, and the error names `--window-id 300`
