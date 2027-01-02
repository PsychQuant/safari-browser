## MODIFIED Requirements

### Requirement: Upload file via file dialog

The system SHALL put the file into the page through JavaScript (DataTransfer) by default, whatever permissions it has. It SHALL use the native macOS file dialog only with `--native` or `--allow-hid`, because the dialog brings Safari to the front and uses the clipboard (#494, #101). `--js` together with one of these two SHALL be a usage error, because they name different ways.

The native file dialog path SHALL choose the file by its URL and press no key (#101):

1. The file SHALL be one regular file. Its path is followed as the file system follows it, symbolic links and a `..` behind one included, before anything in Safari is touched. A file that is not there, or that is something else, SHALL be refused then
2. What is in the clipboard, all items and types, SHALL be read first. When a part cannot be read, or it is more than 64 MiB, the command SHALL fail and leave the clipboard as it is. Then the URL of the file is put there. When it cannot be put back at the end, stderr SHALL say so, and the upload SHALL be reported as what it is: its error stays the error, and a file that arrived is a success
3. One worker process SHALL click the file field, choose "Paste" in the "Edit" menu of Safari (編輯 and 貼上 in Traditional Chinese; in another language the command fails), and, when the dialog stays open with the file selected, press its one button that is named Open, Upload, 打開, 開啟 or 上傳. When there is none, more than one, or it is disabled, the command SHALL fail, and SHALL NOT send a Return in its place. It SHALL wait for what it can see, and not for a fixed time
4. The clipboard SHALL get back what was in it when the worker has ended, whether that worked, failed or ran out of time. When something else was put there meanwhile, that SHALL be left alone, and stderr SHALL say so. What was put back SHALL NOT be written a second time. When the command itself is killed, or the person ends it with Ctrl-C, the worker SHALL end at once as well, so that no file is chosen that the person did not wait for; the clipboard keeps the file, a menu or a dialog that was open stays open, and nothing more is said. A step of `exec` is a command of its own: when `exec` is ended with Ctrl-C in a terminal, the upload that it started goes on. Another program can write to the clipboard between the last look and the write, and macOS has no way to exclude that
5. When a dialog is open in the window already, the command SHALL fail before the clipboard is changed and before Safari comes to the front, with the error that names it, as every command that runs JavaScript does (`blocking-dialog-probe`)
6. One native upload or `pdf` SHALL run at a time for each user, because both take the front. A second one SHALL fail at once, before it asks Safari for anything and before the clipboard is read

When the worker runs into the time limit (`--timeout`), or stops because it sees that the time is over, what the dialog did is not known. The error SHALL be the timeout, with the number of seconds that was given; only when the last question to the page finds that the dialog was cancelled or that the page got another file, it SHALL be that, and what follows here SHALL NOT be said. When the check that follows sees a dialog in that window, a line of its own SHALL name it (`blocking-dialog-probe`). It can be one that the page opened in the click, an alert for example, or the file dialog itself, and that check cannot tell them apart. So the error SHALL NOT say that a dialog blocks the tab, as it does for other commands (#548). With the timeout stderr SHALL always say that the time ran out while the file dialog was being used, that it may be open, to close it with Esc before another try, and how to finish by hand: Cmd+Shift+G in the dialog, and the full path of the file (#518). A step before the worker that runs out of time SHALL NOT say anything of a dialog. What is said when the worker ran out of time SHALL also be to look at the page before another try, because the page can have the file by then, and that a folder above the file with very many entries can need a longer `--timeout`, or a copy of the file in a place that has no such folder above it (#596).

The page SHALL decide whether the upload worked. Before the command reports an error that came after the click, the time limit of the script included, the script SHALL go on asking the page for about a second, in the tab by its place, also while a dialog is still seen, because it can be closing; when the page got the file, the command SHALL succeed. So a dialog that closed by itself, another application in front, something new in the clipboard or another tab that the page opened SHALL NOT make a failure of a file that arrived. After the button of the dialog was pressed the script presses nothing more, and SHALL NOT look any more at which application is in front or at the clipboard.

When the page says that the dialog was cancelled or that it got another file, the error SHALL be that and nothing more, also in the place of the error of the check that failed. Another error that came after the click, other than the timeout, SHALL say what was seen last: that the dialog may still be open, when one is seen in that window or that cannot be told, and not when none is seen; and that the page may have the file already, when the page did not say what it got and either "Paste" was pressed and the page is another one now, does not answer or a dialog is not seen any more, or "Paste" was not pressed and the page is another one now or does not answer, and a dialog is not seen. That it cannot be told whether there is a dialog counts as not seen here.

A relative path SHALL be read from the working directory of the command, whichever way the file goes, and `~` at its start as the home folder: the file dialog itself would read it from the folder that it shows. `.` is dropped and `..` stays as it is written, because a folder before it can be a symbolic link. `File not found` SHALL name the whole path that was looked at, or the path as it was given when the working directory is not known (#395).

The `--js` flag names the default and SHALL be kept for scripts that give it. `--allow-hid` SHALL mean the same as `--native`. In the rest of this specification a `--js` upload is one through JavaScript, also when the flag was not given; only `--frame` asks for the flag itself.

A `--js` upload SHALL send only a regular file, also when it is reached through a symbolic link, with and without `--frame`. A pipe, a device or a folder, and a file that cannot be read, SHALL be refused with an error that says which it is and exit status 1, as for a file that does not exist (one above the 10 MB limit is refused for its size first, as a usage error), without waiting for a pipe that nobody writes to, and nothing SHALL be sent to the page. The path in such an error SHALL be written as the requirement "Upload into a file field inside a frame of the page" says for the lines of `--frame`, with and without `--frame`: a control character as `\u{…}`, and a `\u{` of the path itself with its backslashes doubled.

When using the `--js` path without `--frame`, the system SHALL check `window.location.href` every 10 chunks (not every chunk) to detect page navigation, comparing only the portion before the `#` fragment. The script that makes the buffer SHALL answer the first address, and that of every tenth chunk the one to compare, also when the buffer is gone because another page took the place of the first one: no script is sent for the address alone. On navigation detection, the system SHALL try to remove the chunk buffer before aborting. The error SHALL show the old and new URLs redacted as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says, and SHALL say so when the two look the same once redacted. When the buffer is gone and the address is the same, as after a reload, there is no other address to show: the error SHALL be the one for a buffer that is gone at the last step. At the last step, when the file is put in the field, the address SHALL NOT be compared, whatever the number of chunks: a page can change its own address and keep the document and the field, and the buffer, which a new page does not have, says whether it is the same page. With `--frame` the address is not compared: the field and its document, which the buffer holds, take the place of the check ("Upload into a file field inside a frame of the page"), and the error shows no URL.

Each `--js` upload SHALL collect its chunks in a buffer of its own in the page, a slot as the js-execution requirement on result slots describes it, so that uploads on one page at the same time do not read, empty or remove each other's chunks. When the page does not answer that the buffer was made, the command SHALL fail before it sends a chunk. Before the file is put in the field, the system SHALL check for each chunk that it reached the page; when one is missing, the command SHALL fail with that reason, also when the field is missing, and leave the field as it was. The command SHALL also fail, and leave the field as it was, when the page decodes the chunks to another number of bytes than they hold. A chunk that is sent twice SHALL NOT stand in for one that is missing. When the upload succeeds, the chunks SHALL be dropped and the buffer removed; a page that made the buffer permanent keeps an empty one. When the upload fails, the system SHALL try to remove it, except after a timeout, that of a request to a daemon included, and except when the upload failed because Safari has no tab in front any more. The removal, and nothing else of the upload, is owed to the page (requirement "A request whose client is gone is cancelled" of `persistent-daemon`): a daemon in which it waits for longer than the command does runs it all the same. This holds with `--frame` too. For a target that names a tab (a URL flag, `--document`, `--tab` or `--tab-in-window`), the attempt goes to the place in which the last script of the upload that answered ran, whatever address that place shows now, and the target SHALL NOT be looked up again for it, because that lookup can wait in a daemon for longer than the command does, and the removal would then not be sent. Two cases are looked up again: when no script of the upload has answered and the target was not a fixed tab from the start (a URL flag with `--first-match`, any target with `--profile`, and `--window` or `--window-id` with `--tab-in-window` are, when the id of the window could be read), and when the window of the tab had no id that could be read. That lookup belongs to the removal, which could not reach the page without it. When the tab is gone, the windows that are listed for the error message are not owed to the page either. For a target that names only a window, the attempt goes to the tab that is the current one of that window by then, as every script of such an upload does; with `--profile` alone that is the window that was found at the start. Without a target and without `--profile`, the id of the front window is read first, and that read belongs to the removal; what is asked for the error message, when nothing is in front by then, does not. When another page is at that place, also because the tab was moved, the buffer stays where it is, and nothing else is removed: its name is its own. A buffer that stays, also because the process was killed, is reclaimed as any other slot is. That reclaim also removes the buffer of an upload that stood still for more than 600000 milliseconds of page time. When the buffer is gone at the last step, the command SHALL fail, say that the data is not in the page and what may have happened, and leave the field as it was.

#### Scenario: A relative path

- **WHEN** the path of the file does not begin with `/` or `~`
- **THEN** the file in the working directory of the command is uploaded, through JavaScript and through the file dialog

##### Example: a file that is not there

- **GIVEN** a working directory without a file `absent.bin`
- **WHEN** user runs `safari-browser upload "input[type=file]" absent.bin`
- **THEN** the command fails with `File not found` and the whole path of `absent.bin` in that directory

#### Scenario: A file that --js does not send

- **WHEN** the path of an `upload --js` names something other than a regular file that can be read
- **THEN** the command fails and says so, and the field keeps what it has

##### Example: a pipe

- **GIVEN** a pipe that nobody writes to, a folder, `/dev/null`, and a file without permission to read it
- **WHEN** `safari-browser upload --js "input[type=file]" <path>` runs with each, with and without `--frame`
- **THEN** the first three are refused as not a regular file, the last one with the reason of the system, and no script is run in the page

##### Example: the name in the error

- **GIVEN** a folder whose name is `a`, a line break, and `b\u{a}c`, and a file without permission to read it whose name is `d`, a line break, and `e`
- **WHEN** `safari-browser upload --js "input[type=file]" <path>` runs with each, with and without `--frame`
- **THEN** the errors have `a\u{a}b\\u{a}c` and `d\u{a}e`

#### Scenario: Upload with --native

- **WHEN** user runs `safari-browser upload "input[type=file]" "/path/to/file" --native` and Accessibility permission is granted
- **THEN** the file is chosen in the native file dialog by its URL, and the page has it

#### Scenario: Native upload sends no keystroke

- **WHEN** a file is chosen in the file dialog of `upload --native`
- **THEN** no key is pressed and no mouse event is sent

##### Example: the script

- **GIVEN** the script of the worker for a file, a field and a target
- **WHEN** it is made
- **THEN** it has no `keystroke`, no `key code` and no Go to Folder panel, and acts on the menu and the button through Accessibility

#### Scenario: Native upload resolves symbolic links

- **WHEN** the path of an `upload --native` goes through a symbolic link, and has a `..` behind it
- **THEN** the file is the one that the file system leads to
- **AND** a folder, `/dev/null` and a path that names nothing are refused, with nothing said about the clipboard

#### Scenario: Native upload with an element that is not there

- **WHEN** the page has no field for the selector of an `upload --native`
- **THEN** the error is `Element not found` with the selector, and no file dialog is opened

##### Example: only the answer of the script

- **GIVEN** a worker that ended with a message that holds the text of a missing field at another place than its end, and one that ran out of time with that text in its command line
- **WHEN** the command words the error
- **THEN** it is `Element not found` for neither

#### Scenario: Upload without a flag goes through JavaScript

- **WHEN** user runs `safari-browser upload "input[type=file]" "/path/to/file"`
- **THEN** the file is put in through JavaScript

##### Example: whatever permissions there are

- **GIVEN** a small file, and Accessibility granted or not
- **WHEN** `upload` runs without `--js`, `--native` and `--allow-hid`
- **THEN** no script opens a file dialog, activates Safari or raises a window, and the way the file goes in does not depend on what is granted

#### Scenario: The Edit menu is filled a moment after it opens

- **WHEN** the "Edit" menu is open, and "Paste" is not in it yet or cannot be used yet
- **THEN** the worker looks at the menu again, at most ten times in about half a second, and checks before each time that Safari and the window are still in front, that the clipboard still holds the file and that the time is not over
- **AND** it opens the menu once and chooses "Paste" at most once

##### Example: looks at the menu

| The first two looks find | The third finds | Result |
| ------------------------ | --------------- | ------ |
| no menu, no "Paste", or one that cannot be used | "Paste" | it is chosen once |
| the same | the same, and so does every other look | the upload stops after ten looks, and nothing was pasted |
| the same, and then the person goes to another app or copies something, or the time is over | it is not asked | the upload stops, and nothing was pasted |

#### Scenario: The time runs out in the file dialog

- **WHEN** the worker that clicks the field and uses the file dialog does not end within its time limit
- **THEN** the command fails with the timeout, and stderr says what to do about the dialog, also when a dialog is seen

##### Example: what is said then

| What fails, and with what | The error | On stderr, that the dialog may be open |
| --- | --- | --- |
| the worker, stopped at the time limit of 60 s | `Process timed out after 60 seconds: native file upload` | yes |
| the worker, which sees by itself that the 60 s are over | the same | yes |
| the worker, because Safari lost the focus before the field was clicked | that | no |
| the worker, because there is no such field | `Element not found`, with the selector | no |

##### Example: a dialog that is seen after the click

- **GIVEN** a worker that ran out of time, and a dialog in that window with the text `Which kind of file?`
- **WHEN** the check that follows sees that dialog
- **THEN** the error is the timeout
- **AND** stderr has one line that names the dialog and its text, and says that the file dialog may be open
- **AND** when the check sees no dialog, or could not look at the whole window, no line gives the text of one, and stderr says that the file dialog may be open; the look at all windows of `blocking-dialog-probe` follows, and a dialog in another window has its line too

#### Scenario: Native upload restores clipboard

- **WHEN** user has text "important data" in clipboard and runs `upload --native`
- **THEN** after upload completes, the clipboard contains "important data" (restored)

##### Example: after a failure

- **GIVEN** text in the clipboard
- **WHEN** the worker fails
- **THEN** the text is there again, the error is that of the worker, and no second worker is started

##### Example: it cannot be put back

- **GIVEN** text in the clipboard, and a clipboard that takes nothing at the end
- **WHEN** the worker fails, with a timeout or because there is no such field
- **THEN** the error is that timeout, or `Element not found`, and one line on stderr says that the clipboard could not be put back
- **AND** when the worker succeeds, the command succeeds, with the same line

##### Example: nobody reads stderr any more

- **GIVEN** text in the clipboard, and an upload whose stderr goes to a program that has ended
- **WHEN** a line would be written there, from the check of System Events on
- **THEN** the line is lost, the upload goes on, and the text is in the clipboard again at the end
- **AND** a line before that check can end the command, when nothing is in the clipboard and no dialog is open yet

##### Example: the person copied something meanwhile

- **GIVEN** text in the clipboard
- **WHEN** the person copies something else while the worker runs
- **THEN** what the person copied stays, and a line on stderr says that it was left alone

#### Scenario: The upload stops with its file dialog open

- **WHEN** the worker stops after it clicked the file field, for a reason other than the time, because another file is selected for example
- **THEN** the error says why, that the file dialog may still be open, and to press Esc in it before another try
- **AND** an error from before the click says nothing of a dialog

##### Example: what was seen last

| After "Paste", what the page answers | A dialog in the window | What the error adds |
| --- | --- | --- |
| no file yet | yes | the dialog may still be open |
| no file yet | no | the page may have the file already |
| no file yet | that cannot be told | both |
| it is another page now, or it does not answer | no | the page may have the file already |
| it is another page now, or it does not answer | yes, it is closing for example | both |
| it got another file, or the dialog was cancelled | yes, no, or that cannot be told | nothing: the error is that |

#### Scenario: A dialog is open before a native upload

- **WHEN** a page shows a dialog, with the text `Leave the page?` for example, and `upload --native` runs for that window, with or without a target
- **THEN** the command fails and names that dialog, no worker is started, and the clipboard is as it was

#### Scenario: A file that arrived is a success

- **WHEN** the page got the file, and the dialog closed by itself, another application came to the front, something was copied, or the time of the script was over
- **THEN** the command succeeds

#### Scenario: The page changes when it gets the file

- **WHEN** a page goes to another address as soon as it gets the file, so that nothing can be asked of it any more
- **THEN** the command fails and says that the page changed, and to look at the page before another try because it may have the file already

#### Scenario: The file dialog is cancelled

- **WHEN** the person cancels the file dialog, at any moment after it was opened, or the file that is chosen in it is the one that the field holds
- **THEN** the command fails at once and names these two reasons, and does not wait for the time to be over

#### Scenario: Two native uploads at once

- **WHEN** a second `upload --native` starts while the first one uses the clipboard
- **THEN** the second one fails before it asks Safari for anything, and the clipboard of the first one stays as it is

#### Scenario: JS upload detects navigation

- **WHEN** user runs `safari-browser upload --js "input" "/path"` and navigates away during chunking
- **THEN** the system tries to remove its chunk buffer from the page and aborts with an error message showing the old and new URLs without their query strings (ignoring fragment differences)
- **AND** when the two URLs look the same once redacted, the message says that they differ in a part that is not shown

##### Example: another page

- **GIVEN** a file of 1,650,000 bytes, which is sent in eleven chunks, and a page at `https://w1.example/form`
- **WHEN** the page `https://w1.example/login?next=SECRET` takes its place before the fifth chunk
- **THEN** the upload ends after the tenth chunk, and the error names `https://w1.example/form` and `https://w1.example/login?…`

##### Example: the page was reloaded

- **GIVEN** the same file and page
- **WHEN** the page is loaded again at the same address before the fifth chunk
- **THEN** the upload ends after the tenth chunk, and the error says that the data of the upload is not in the page and names no address

#### Scenario: The page changes during an upload of fewer than ten chunks

- **WHEN** the page changes while an `upload --js` of fewer than ten chunks runs
- **THEN** the field gets the file when the document is still the same one, and no field gets it otherwise

##### Example: only its address

- **GIVEN** a file of 300,000 bytes, which is sent in two chunks
- **WHEN** the page changes its own address with `history.replaceState`, while a chunk is sent or just before the last step
- **THEN** the field holds the whole file and the command succeeds

##### Example: another page

- **GIVEN** the same file
- **WHEN** another page takes the place of the first one at the same moments
- **THEN** the command fails and says that the data of the upload is not in the page, and the field of the new page stays empty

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

##### Example: the page decodes fewer bytes

- **GIVEN** a file of 300 bytes
- **WHEN** the page's own `Uint8Array.fromBase64` gives back two bytes
- **THEN** the command fails with "Incomplete file bytes" and the field stays empty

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
