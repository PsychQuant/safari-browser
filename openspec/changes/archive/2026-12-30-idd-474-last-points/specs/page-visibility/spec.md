## MODIFIED Requirements

### Requirement: A new window in a profile is told by its id

`open <url> --new-window --profile P --allow-hid` SHALL press File > New Window > New P Window in Safari's menu, and open the URL in the window whose id was not there before and which belongs to P, once two listings in a row show it as the only one and no other was seen before it. When the id of a window that is already open cannot be read, nothing SHALL be pressed. Just before the press the ids of all windows SHALL be read once more, in one Apple event, and each of them counts as one that was there before: listing the windows with their tabs takes several, and a window that opened meanwhile is not in that list (#474). The labels known are the English and the Traditional Chinese ones. When the menu or its item is not found, nothing SHALL be pressed. The windows SHALL NOT be listed again after 30 seconds; the wait ends as soon as the window is told. A listing that fails because the windows changed meanwhile, which the new window does itself, SHALL count as one that shows nothing, and the windows are listed again. When no new window of P is seen twice in a row within the 30 seconds, when there is more than one, when the id of a window of P cannot be read, or when the windows cannot be listed for another reason, the URL SHALL NOT be opened anywhere and the error SHALL say which of these it was. When no answer from Safari's menu arrives, because it takes too long or because the daemon that was asked stops or its connection ends, the error SHALL say so, without naming slowness as the cause, and that it is not known whether the item was pressed; when the URL cannot be set on the window that was told, that it is not known whether the page was opened. Each of these errors SHALL say how to open the page in the window: by its id when exactly one new window was seen, also by a listing that ended after the 30 seconds, unless the id of another window of P could not be read then, and else by how to list the windows of P, with the ids of those that were open before the press, among them each window that opened while they were listed, whichever profile it belongs to, so that none of them is taken for it. It SHALL ask for the address with its `https://`, because `open <url> --window-id` gives the address to the page that the window shows. When the GUI session is locked or not available the command SHALL fail before it presses anything; it SHALL look once before it lists the windows and once more just before the press. The URL SHALL be given to the window as `open --new-window` gives it, not to the page that the window starts with: one without a scheme is not a path on that page's site. After that Safari SHALL be brought to the front, because a window that another app covers is hidden. A window of P that the user or a page opens at that moment, while the menu opens none or its window is listed later, cannot be told from the command's own.

#### Scenario: A window opens while the others are listed

- **WHEN** a window of the profile opens after its place in the list was read, and before the menu item is pressed
- **THEN** it is not taken for the window that the menu opens

##### Example: the menu opens none

- **GIVEN** window 101 (Work), and window 300 (Work) that opens while the windows are listed
- **WHEN** the item is pressed for Work and no window appears
- **THEN** the URL is opened nowhere, and the command fails after the 30 seconds
- **AND** the error names 101 and 300 as windows that were open before the press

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

##### Example: one without an id in a listing that ends late

- **GIVEN** window 101 (Work) before a press for Work, and a listing that ends after the 30 seconds
- **WHEN** it shows 101, 300 and a window of Work whose id cannot be read, or 300 was seen before and it shows 101 and that window
- **THEN** the error does not name 300 and says how to list the windows of Work

##### Example: how to find it

- **GIVEN** windows 101 and 102 (Work) that were open before the press
- **WHEN** no new window is seen, several are, an id cannot be read, the windows cannot be listed, or the menu does not answer
- **THEN** the error names `documents --profile 'Work' --json`, the ids 101 and 102 as the old ones, `--window-id <id>`, and `https://`
- **AND** when window 300 was seen and then the windows cannot be listed, or the URL cannot be set, the error names `--window-id 300`

##### Example: no answer from the menu

- **GIVEN** a press for Work whose script takes more than 15 seconds, whose daemon stops, or whose connection to the daemon ends
- **WHEN** the command gives up
- **THEN** the error says that no answer from Safari's menu arrived and gives that reason, and does not say that the menu was slow when it was not

##### Example: one with an id and one without

- **GIVEN** a press for Work after which window 300 (Work) and a window of Work whose id cannot be read are listed
- **WHEN** the command gives up
- **THEN** the error does not name window 300, and says how to list the windows of Work
