## MODIFIED Requirements

### Requirement: Upload file via file dialog

The system SHALL use the native macOS file dialog by default when Accessibility permission is granted. When Accessibility permission is NOT granted, the system SHALL automatically fall back to JS DataTransfer injection with a stderr warning.

The native file dialog path SHALL:
1. Use clipboard paste (`Cmd+V`) instead of `keystroke` for path input
2. Save and restore the user's clipboard content before and after the paste
3. Use `repeat until exists` polling instead of fixed `delay` for all dialog state transitions
4. Use `AXDefault` button attribute to click the confirm button (locale-independent), with `keystroke return` as fallback

The `--js` flag SHALL force JS DataTransfer regardless of permission state. The `--native` and `--allow-hid` flags SHALL be kept for backward compatibility.

A `--js` upload SHALL send only a regular file, also when it is reached through a symbolic link, with and without `--frame`. A pipe, a device or a folder, and a file that cannot be read, SHALL be refused with an error that says which it is and exit status 1, as for a file that does not exist (one above the 10 MB limit is refused for its size first, as a usage error), without waiting for a pipe that nobody writes to, and nothing SHALL be sent to the page.

When using the `--js` path without `--frame`, the system SHALL check `window.location.href` every 10 chunks (not every chunk) to detect page navigation, comparing only the portion before the `#` fragment. On navigation detection, the system SHALL try to remove the chunk buffer before aborting. The error SHALL show the old and new URLs redacted as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says, and SHALL say so when the two look the same once redacted. With `--frame` the address is not compared: the field and its document, which the buffer holds, take the place of the check ("Upload into a file field inside a frame of the page"), and the error shows no URL.

Each `--js` upload SHALL collect its chunks in a buffer of its own in the page, a slot as the js-execution requirement on result slots describes it, so that uploads on one page at the same time do not read, empty or remove each other's chunks. When the page does not answer that the buffer was made, the command SHALL fail before it sends a chunk. Before the file is put in the field, the system SHALL check for each chunk that it reached the page; when one is missing, the command SHALL fail with that reason, also when the field is missing, and leave the field as it was. A chunk that is sent twice SHALL NOT stand in for one that is missing. When the upload succeeds, the chunks SHALL be dropped and the buffer removed; a page that made the buffer permanent keeps an empty one. When the upload fails, the system SHALL try to remove it, except after a timeout, that of a request to a daemon included, and except when the upload failed because Safari has no tab in front any more. The removal, and nothing else of the upload, is owed to the page (requirement "A request whose client is gone is cancelled" of `persistent-daemon`): a daemon in which it waits for longer than the command does runs it all the same. This holds with `--frame` too. For a target that names a tab (a URL flag, `--document`, `--tab` or `--tab-in-window`), the attempt goes to the place in which the last script of the upload that answered ran, whatever address that place shows now, and the target SHALL NOT be looked up again for it, because that lookup can wait in a daemon for longer than the command does, and the removal would then not be sent. Two cases are looked up again: when no script of the upload has answered and the target was not a fixed tab from the start (a URL flag with `--first-match`, any target with `--profile`, and `--window` or `--window-id` with `--tab-in-window` are, when the id of the window could be read), and when the window of the tab had no id that could be read. That lookup belongs to the removal, which could not reach the page without it. When the tab is gone, the windows that are listed for the error message are not owed to the page either. For a target that names only a window, the attempt goes to the tab that is the current one of that window by then, as every script of such an upload does; with `--profile` alone that is the window that was found at the start. Without a target and without `--profile`, the id of the front window is read first, and that read belongs to the removal; what is asked for the error message, when nothing is in front by then, does not. When another page is at that place, also because the tab was moved, the buffer stays where it is, and nothing else is removed: its name is its own. A buffer that stays, also because the process was killed, is reclaimed as any other slot is. That reclaim also removes the buffer of an upload that stood still for more than 600000 milliseconds of page time. When the buffer is gone at the last step, the command SHALL fail, say that the data is not in the page and what may have happened, and leave the field as it was.

#### Scenario: A file that --js does not send

- **WHEN** the path of an `upload --js` names something other than a regular file that can be read
- **THEN** the command fails and says so, and the field keeps what it has

##### Example: a pipe

- **GIVEN** a pipe that nobody writes to, a folder, `/dev/null`, and a file without permission to read it
- **WHEN** `safari-browser upload --js "input[type=file]" <path>` runs with each, with and without `--frame`
- **THEN** the first three are refused as not a regular file, the last one with the reason of the system, and no script is run in the page

#### Scenario: Upload with Accessibility permission

- **WHEN** user runs `safari-browser upload "input[type=file]" "/path/to/file"` and Accessibility permission is granted
- **THEN** the system uses native file dialog with clipboard path input, completing in under 2 seconds of keyboard control

#### Scenario: Upload without Accessibility permission

- **WHEN** user runs `safari-browser upload "input[type=file]" "/path/to/file"` and Accessibility permission is NOT granted
- **THEN** the system falls back to JS DataTransfer with a stderr message indicating how to enable native upload via System Settings

#### Scenario: Clipboard preserved during upload

- **WHEN** user has text "important data" in clipboard and runs upload
- **THEN** after upload completes, the clipboard contains "important data" (restored)

#### Scenario: JS upload detects navigation

- **WHEN** user runs `safari-browser upload --js "input" "/path"` and navigates away during chunking
- **THEN** the system tries to remove its chunk buffer from the page and aborts with an error message showing the old and new URLs without their query strings (ignoring fragment differences)
- **AND** when the two URLs look the same once redacted, the message says that they differ in a part that is not shown

#### Scenario: Two uploads on one page at the same time

- **WHEN** a second `upload --js` to another field of the page starts while the first one is still sending its chunks
- **THEN** each field holds the file of its own upload, complete
- **AND** neither upload leaves a buffer in the page

##### Example: Two files of 300,000 bytes

- **GIVEN** a page with two file fields, a file of 300,000 letters A and a file of 300,000 letters B
- **WHEN** the scripts of the upload of B run between those of the upload of A
- **THEN** the first field holds 300,000 letters A and the second field holds 300,000 letters B

#### Scenario: A part of the file did not reach the page

- **WHEN** one of the chunks of an `upload --js` does not reach the page, or the buffer is gone at the last step
- **THEN** the command fails and says which of the two it was
- **AND** the field keeps the file that it had

##### Example: The second chunk is lost and the first one runs twice

- **GIVEN** a file that is sent in three chunks, the first two of the same length
- **WHEN** the first chunk runs twice in the page and the second one does not run
- **THEN** the command fails with "only part of the file reached the page"

#### Scenario: The upload fails after a part of the file reached the page

- **WHEN** a chunk of an `upload --js` fails for a reason other than a timeout
- **THEN** the removal of the buffer is sent as something owed to the page, and no other script of the upload is

##### Example: the tab moved, or closed

- **GIVEN** a tab that `--url` named, which moved from position 2 to position 1 of window 7 after the first script, and then a chunk that failed
- **WHEN** the removal is sent
- **THEN** it goes to tab 1 of window 7, where the last script that answered ran
- **AND** when that tab has closed by then, the windows are listed for the message, and only the removal is marked as owed

##### Example: the removal waits in the daemon

- **GIVEN** a file of 300,000 bytes, sent in two or more chunks without a target
- **WHEN** a chunk fails
- **THEN** two scripts are sent after it, both marked as a clean-up: the read of the id of the front window and the removal of the buffer
- **AND** nothing before them is marked

##### Example: a field in a frame

- **GIVEN** an upload with `--frame` in two chunks
- **WHEN** the second chunk fails
- **THEN** only the removal of the slot is marked

##### Example: a tab named by its address

- **GIVEN** an upload to a tab named by `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--document` or `--window-id`
- **WHEN** a chunk fails
- **THEN** exactly one more script is sent, and it is the removal, in the same tab of the same window (with `--window-id` alone, in the current tab of that window)

##### Example: a field in a frame of a tab named by its address

- **GIVEN** an upload with `--frame` to a tab named by `--url`
- **WHEN** a chunk fails
- **THEN** exactly one more script is sent, and it is the removal, in the tab the chunks went to

##### Example: the first script was lost

- **GIVEN** an upload with `--frame` to a tab named by `--url`, whose first script made the slot and whose answer was lost
- **WHEN** the upload fails
- **THEN** the windows are listed once more and the slot is removed, and both are marked
