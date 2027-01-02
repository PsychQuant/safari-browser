# file-upload Specification

## Purpose

TBD - created by archiving change 'phase2-advanced-features'. Update Purpose after archive.

## Requirements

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


<!-- @trace
source: fix-pr-716-review
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Tests/SafariBrowserTests/UploadBufferIsolationTests.swift
-->

---
### Requirement: Upload command accepts full TargetOptions on all execution paths

The `upload` command SHALL accept `--url <pattern>`, `--window <n>`, `--tab <n>`, and `--document <n>` targeting flags regardless of whether the execution path is `--js` (JavaScript DataTransfer) or `--native` / `--allow-hid` (the file dialog). When targeting flags are supplied and the upload takes the native path, the system SHALL resolve the target through the native path resolver, after `--window <n>` was resolved to the window's id at command start (document-targeting, "Window number resolved to its id at command start"), and SHALL name the window `window id <id>` in every later step (document-targeting, "Window-level commands act on the window they resolved"): the AppleScript that checks a tab the resolution names and makes it current when it is not, the read that checks the target exists, and the script of the worker, which holds that one window from its first statement to its last. Without a targeting flag and without `--profile` the window is the one that is in front when the command starts, held by its id in the same way. When Safari gives no id for the window, the command SHALL fail without switching a tab or opening a file dialog; a page or a window that is not there says so first.

When the resolution names a tab, the read SHALL make, in its own AppleScript and before it reads, the three checks document-targeting asks of a step in a named tab: the window still has a tab at that position (else a document-not-found error), the tab is still the window's current tab, and, when it was found by its URL, it passes the URL check of document-targeting (else a target-changed error). The worker SHALL make the same checks again in its first Safari block, before it raises the window, activates Safari or touches the page, and SHALL also check there that the window is open. It gets what the URL check needs as data and not as script text: the flag, its pattern and the address that the resolution read. Its answer SHALL be the one that the AppleScript of the other steps gives for the same page. The worker reads the page's URL once in that block, and the value it read is both the one the check is made on and the one every later check compares with. A check that fails in that block is reported as document-targeting, "Window-level commands act on the window they resolved", says: a document-not-found error, or the target-changed error of a check that failed after the tab script. Nothing was clicked, raised or opened then. A pattern of more than 65,536 bytes that would have to be compared SHALL be refused before a tab is switched.

Before the click, before the "Edit" menu is opened and before the button of the dialog is pressed, the worker SHALL check that the window is still open and in front, that its current tab is the same one and still shows that URL, compared with regard to case, that the file field is still the same one in the same document, that Safari is the frontmost application, that the clipboard still holds what the command put there, and that there is time left. While the "Edit" menu is open Safari answers nothing, so before "Paste" is pressed the worker SHALL check only that Safari is the frontmost application, that the window in front is still that window, known by its id, with one dialog, the clipboard and the time. The title of the window SHALL count at no step, because a page may change it. When one of these fails the worker SHALL stop and do nothing further, except to close the menu that it opened; this is the script's own error, not a document-not-found error, and the page is asked first ("Upload file via file dialog").

The `upload` command SHALL NOT reject `--url`, `--tab`, or `--document` at validation time when `--native` or `--allow-hid` is also specified.

#### Scenario: upload --native --url resolves to target window

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/`
- **AND** user runs `safari-browser upload --native "input[type=file]" "/tmp/audio.mp3" --url plaud`
- **THEN** the system SHALL resolve `--url plaud` to the plaud window index
- **AND** SHALL raise the plaud window to the front
- **AND** SHALL choose the file in the file dialog of that window

#### Scenario: upload --native --url fails for non-matching pattern

- **WHEN** Safari has no window whose URL contains `xyz`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url xyz`
- **THEN** the system SHALL throw `documentNotFound` with `pattern: "xyz"` and the available document URLs
- **AND** SHALL NOT open a file dialog or change the clipboard

#### Scenario: upload --native --url fails for ambiguous pattern

- **WHEN** Safari has two plaud windows with URLs `https://web.plaud.ai/file/a` and `https://web.plaud.ai/file/b`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL throw `ambiguousWindowMatch` listing both matches
- **AND** SHALL NOT open a file dialog or change the clipboard

#### Scenario: native upload names the window by its id in every step

- **WHEN** user runs `safari-browser upload --native "input[type=file]" /tmp/f.txt --window 2` and window 2 has id 5822 when the command starts
- **THEN** the read that checks the target and the script of the worker name `window id 5822`
- **AND** no AppleScript sent after the id was read names `window 2`

##### Example: native upload by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Steps after the resolution |
| --- | --- |
| `upload --native "input" f.txt --window 2` | read on `document of window id 5822`; the worker holds `window id 5822`, checks no tab and compares no address |
| `upload --native "input" f.txt --url work.example/a2` | one AppleScript checks the URL of `tab 2 of window id 5822` and makes it current; read in tab 2 of window id 5822 while it is the current tab; the worker checks that tab again (the window is open; the tab is there; it is current; its URL, read once, passes the URL check), then raises the window; it makes no tab current |
| `upload --native "input" f.txt --url work.example/a1` | one AppleScript checks the URL of `tab 1 of window id 5822`, and no tab is made current; read in tab 1 while it is the current tab |
| `upload --native "input" f.txt --url work.example/a2`, when tab 1 is made current again before the read | the upload stops with a target-changed error that says the tab had been made current; no worker runs |
| `upload --native "input" f.txt --url work.example/a2`, when tab 2 shows another URL before the read | the upload stops at the read with that target-changed error; no worker runs |
| `upload --native "input" f.txt --url-regex 'a2$'`, when tab 2 shows `https://work.example/x/a2` (which the pattern still matches) before the read or before the worker | the upload stops with that target-changed error: for a regular expression the URL is compared with the one the resolution read |
| `upload --native "input" f.txt --url work.example/a2`, when the worker finds tab 2 showing `https://work.example/a2#next` | it goes on |
| `upload --native "input" f.txt --url work.example/a2 --first-match`, when the worker finds tab 2 showing `https://work.example/a2#next` | the target-changed error; nothing is raised |
| `upload --native "input" f.txt --url work.example --first-match`, when tab 1 closes after the resolution and `https://work.example/a2` takes its position | the tab script stops the upload; no tab is made current |
| `upload --native "input" f.txt --window-id 5822 --tab-in-window 2`, when tab 2 is closed before the read | the upload stops at the read with a document-not-found error whose pattern is `window id 5822 tab 2` |
| `upload --native "input" f.txt` | the worker holds `window id 4711`, which is in front |

#### Scenario: The page changes before the file dialog opens

- **WHEN** the page, the tab or the window of a native upload is another one when the worker starts than the one that was found
- **THEN** the worker stops, and nothing is raised, clicked or opened

##### Example: nothing is raised

| When the worker looks, for tab 2 of a window that was found by its URL | It ends with error number |
| --- | --- |
| the window is gone | 9002 |
| the window has one tab | 9003 |
| tab 1 is current | 9001 |
| tab 2 shows another page | 9001 |

##### Example: the comparison of the worker

- **GIVEN** each URL flag, with and without `--first-match`, and a window with and without an id, and addresses with and without a part behind `#`, with other letter case, with another query, and of more than 2,000 characters
- **WHEN** the worker and the AppleScript of the tab switch compare the same page
- **THEN** both give the same answer

##### Example: the error

- **GIVEN** a worker that ended with 9001, 9002, 9003, or an error of System Events
- **WHEN** the command words it
- **THEN** it is the target-changed error of a check after the tab script, the document-not-found error, the same, or that error as it is

#### Scenario: The window or the tab is gone before the file dialog opens

- **WHEN** the window of a native upload has closed when the worker starts, or has no tab any more at the position that was found
- **THEN** the command fails with the document-not-found error, and nothing was raised, clicked or opened

#### Scenario: Native upload holds one window

- **WHEN** the order of the windows changes after the window of a native upload was found, with or without `--profile`
- **THEN** every later step is for the window that was found

##### Example: the order of the windows changes

- **GIVEN** window id 41 of the profile `Personal` in front and window id 42 of the profile `Work` behind it, and an order that changes after each step
- **WHEN** a file is uploaded with `--profile Work`, alone, with `--url` or with `--window 1`
- **THEN** the worker is for window id 42

##### Example: Safari does not say which window it is

- **GIVEN** a Safari that gives no id for window 2
- **WHEN** a file is uploaded with `--window 2`
- **THEN** no tab is switched and no file dialog opened, and the error names `--window-id`; when there is no window 2, the error says that

---
### Requirement: Upload command preserves 10 MB JS hard cap under targeting flags

The system SHALL enforce the existing 10 MB hard cap on `--js` execution path (established by #24) regardless of targeting flags. An upload without `--native` and `--allow-hid` takes that path, so the cap holds for it too; the error SHALL name `--native`, and say that it needs Accessibility and brings Safari to the front (#494). It SHALL say to run the same command again with `--native`, in the place of `--js` when that was given, and that `--native` takes the same targeting flags; it SHALL NOT hold a command line made of the selector and the file, which would leave out the flags that name the tab (#474).

#### Scenario: A large file without --native is refused

- **WHEN** user runs `safari-browser upload "input" "/tmp/131MB.mp3" --url plaud` without `--native` and `--allow-hid`
- **THEN** the command fails before anything is sent to Safari, and the error names `--native`

#### Scenario: A file above the limit names the way out

- **WHEN** a file above 10 MB is refused, with or without `--js`, and `--frame` was not given
- **THEN** the error says to run the same command again with `--native`, and, when `--js` was given, that it takes the place of `--js`; the error has no command line of its own to copy

##### Example: the same command with --native

- **GIVEN** a file of 11 MB, a selector with quotes, and a tab named with `--window-id 7 --tab-in-window 2`
- **WHEN** the upload is refused
- **THEN** the error names `--native` and that it takes the same targeting flags, and holds neither the selector nor `upload --native`

---
### Requirement: Upload into a file field inside a frame of the page

`upload --js` SHALL accept `--frame <css>`. The frame SHALL be looked up in the page itself, and the file input inside that frame's document; frames inside frames are not searched. `--frame` SHALL be refused as a usage error without `--js`, with `--native` or `--allow-hid`, with an `@eN` ref for the frame or the input, and with an empty selector.

Before any part of the file is sent, and again before the field is given the file, the system SHALL stop with an error of its own for each of these: a selector that is not valid CSS; no frame, or more than one element, matching `--frame`; an element that is not a frame; a frame whose document the page may not read; no element, or more than one, matching the input's selector in the frame; an element that is not a file field of HTML, that is, `<input type=file>` in the HTML namespace. The system SHALL NOT try another way into a frame it may not read, and SHALL NOT look in other frames.

The file SHALL be made with the constructors of the frame's own window, assigned to the field, and followed by an `input` and a `change` event that bubble. The transfer object SHALL hold exactly that file before it is assigned, and the frame and the field SHALL be looked up once more after the constructors ran, which are the page's own code; when either is not so, nothing is assigned. A field that does not hold exactly that file after the assignment SHALL be an error, and no event is sent. After the events the field SHALL NOT be read: a page can take the file and empty the field while it handles them. The errors that `--frame` brings write the control characters of a selector, or of what the page answers, out as `\u{…}`. On success one line on stderr, with control characters written out the same way, SHALL name the file, its size, the field and the frame, from what was known before the events. Two different texts SHALL NOT be written the same: backslashes directly before such a sequence, or before a `u{` that is in the text itself, are doubled, and any other backslash stays as it is.

The transferred chunks SHALL be kept apart for each call, so that two uploads in one page do not mix, and the command SHALL ask the page to remove them on an error, except after a timeout, when the page is busy and would be waited for again; then, and when that call fails too, they stay until a later command that keeps something in the page removes them, or the page is left. The field SHALL get the file only in the document in which the checks were made and only if it is still the same element of the same document, and only if all chunks arrived; otherwise the command SHALL fail and no event is sent. A chunk that is missing SHALL be the reason that is given also when the field is gone; when the chunks are gone the error SHALL say that the data is no longer in the page and what may have happened. No later element of the same selector is given the file.

The size limit and the targeting of `--js` SHALL hold with `--frame`. The limit, and the warning above 5 MB, count the file behind a symbolic link, with and without `--frame`. The limit is checked before the file is read, and once more after; the warning is about the file that was read, is written once, and comes before anything is sent to the page. The file SHALL be closed when it was read, before anything is sent. A path that names no file, as the name of a file with a `/` after it does, SHALL be reported as `File not found`, whatever the size of the file without the `/`. Above the limit, the error with `--frame` SHALL NOT suggest `--native`, which cannot reach a field in a frame, and neither SHALL the warning above 5 MB, with or without `--frame`: the file still goes in through JavaScript, and the file dialog would take the person's screen. The operation is Non-interfering. Without `--frame`, the field lookup and the event sent SHALL stay as they are: the first matching element of the page, and `change`.

#### Scenario: A field in a same-origin frame

- **WHEN** the frame and the input inside it each match one element
- **THEN** the field gets the whole file, made by the frame, and then an `input` and a `change` event

##### Example: a picker that empties the field

- **GIVEN** a frame `iframe.picker` with one `input[type=file]`, whose `change` handler takes the file and empties the field
- **WHEN** `safari-browser upload --js "input[type=file]" "a'b.pdf" --frame iframe.picker` runs with a file of 5 bytes
- **THEN** the field saw `input` and then `change` while it held `a'b.pdf`, 5 bytes, `application/pdf`, a file of the frame's own, and the command succeeds

##### Example: a window that is not in front

- **GIVEN** a file of 300,000 bytes, which is sent in two chunks
- **WHEN** it is uploaded into the frame with `--window-id 4711`
- **THEN** each of the four scripts addresses `window id 4711`

##### Example: a file above 5 MB

- **GIVEN** files of 5, 6 and 11 MB
- **WHEN** each is uploaded, with and without `--frame`
- **THEN** 5 MB brings no warning, 6 MB brings the same one in both cases, once the file was read and without `--native` in it, and 11 MB is refused before it is read; only the error without `--frame` advises `--native`
- **AND** when the files cannot be read, 6 MB fails without the warning, and 11 MB is refused as before

#### Scenario: A path that names no file

- **WHEN** `upload --js` is given the name of a file with a `/` after it, with or without `--frame`
- **THEN** the command fails with `File not found`, and the 10 MB limit is not mentioned

##### Example: a big file with a slash after its name

- **GIVEN** a file `big.bin` of 11 MB
- **WHEN** `safari-browser upload --js input big.bin/` runs
- **THEN** the error is `File not found` for `big.bin/`; without the slash it is the 10 MB limit

#### Scenario: A file above 5 MB behind a link that changes

- **WHEN** the file of an `upload --js` is named by a symbolic link, and the link is changed after the size was checked
- **THEN** the warning above 5 MB is about the file that is read, and the file is closed before anything is sent

##### Example: the note

| The link leads to, when checked | when read | The warning is written |
| --- | --- | --- |
| 5 bytes | 6 MB | once |
| 6 MB | 6 MB | once |
| 6 MB | 5 bytes | not at all |

The same holds without `--js`, and the note is written before the first script runs in the page.

##### Example: closed when it was read

- **GIVEN** a file of 5 bytes
- **WHEN** it was read for the upload
- **THEN** the process has no open descriptor for it

#### Scenario: A line that names a file or a selector

- **WHEN** a text with a line break and a text with the characters `\u{a}` are written into the line that says what was given to the field, into an error that `--frame` brings, or into the error for a file that `--js` does not send
- **THEN** the two lines differ, and neither has a line break in it

##### Example: a line break and its written form

| Text | Written |
| --- | --- |
| `a`, a line break, `b` | `a\u{a}b` |
| `a\u{a}b` | `a\\u{a}b` |
| `#a\:b` | `#a\:b` |

#### Scenario: A frame that cannot be used

- **WHEN** `--frame` does not name exactly one frame whose document the page can read
- **THEN** the command fails with an error that says which it was, and nothing of the file is sent to the page

##### Example: none, two, another origin, not a frame

| `--frame` matches | The error says |
| --- | --- |
| nothing | no frame matches |
| two frames | it matches 2 elements |
| a `<div>` | it is not a frame |
| a frame whose `contentDocument` is null, or throws | the page may not read it: another origin, or still loading |
| (the selector is `[`) | it is not a valid CSS selector |

#### Scenario: A field that cannot be used in the frame

- **WHEN** the input's selector does not match exactly one file input in the frame
- **THEN** the command fails with an error that says which it was, and nothing of the file is sent to the page

##### Example: none, two, a text field

- **GIVEN** a frame in which `.none` matches nothing, `.two` matches two file inputs, `.text` matches a text field, and `.xml` matches an `input` of `type=file` that is not in the HTML namespace
- **WHEN** each is used as the input's selector
- **THEN** the errors say that no element matches, that 2 elements match, and for the last two that it is not a file field

#### Scenario: Combinations that are refused

- **WHEN** `--frame` is given without `--js`, or together with something it does not work with
- **THEN** the command is a usage error and Safari is not touched

##### Example: without --js, a ref, an empty selector

- **GIVEN** the arguments `input /tmp/x --frame iframe`
- **WHEN** they are given alone, with `--native`, with `--js --native`, with `--js --allow-hid`, with `@e3` as the input, with `@e1` as the frame, or with a blank frame
- **THEN** each is refused; `--js --frame iframe` with a CSS selector is accepted

#### Scenario: The page changes while the file is sent

- **WHEN** the page is replaced, or the field is, after the first check and before the field is given the file
- **THEN** the command fails, no field is given the file, and the page is asked to remove what it has of the file, unless it had stopped answering

##### Example: a new page, a new field

- **GIVEN** an upload into `input[type=file]` in `iframe.picker` whose chunks are being sent
- **WHEN** the page is replaced by a fresh copy of itself, or the field by a new one that the same selector matches
- **THEN** the errors say that the page, or the field, was replaced, and no event is sent

---
### Requirement: Native upload does not mistake existing selection for completion

The command SHALL preserve the pre-existing input selection while opening the chooser. A cancelled chooser or unchanged pre-existing matching File SHALL NOT establish a new successful upload: the trusted `cancel` event that the browser sends to the field for both SHALL end the wait. A trusted delivery that comes after it SHALL still count. An unobserved new change SHALL fail explicitly without clearing the input or retrying confirmation.

#### Scenario: Cancel with an already matching file

- **WHEN** the original input already contains matching metadata and the chooser is cancelled
- **THEN** the command SHALL fail for missing new-selection evidence and SHALL preserve the previous selection

---
### Requirement: Native file timestamp representation is verified with WebKit

The timestamp validator SHALL accept the exact millisecond representation and the measured whole-second truncation representation of a native WebKit File. Names, sizes and fresh-selection evidence SHALL remain required. Tests SHALL exercise real WebKit File objects through an owned public open-panel delegate without displaying a chooser; this SHALL NOT be treated as Safari AX acceptance.

#### Scenario: Native timestamp loses fractional seconds

- **WHEN** a file has modification time 1700000000627 ms and WebKit exposes 1700000000000 ms
- **THEN** metadata validation SHALL accept that exact whole-second representation
- **AND** it SHALL reject 1700000001000 ms and 1700000000100 ms for that expected time

#### Scenario: Pre-epoch native timestamp

- **WHEN** a file has modification time -1999 ms and WebKit exposes -1000 ms
- **THEN** validation SHALL use truncation toward zero and SHALL NOT construct invalid JavaScript by joining two minus signs

---
### Requirement: Native upload records delivery before page handlers consume the input

The command SHALL capture file count, name, size and modification time on the first trusted input or change event for the original input while its document, URL, selector and file-input mode still match. It SHALL retain the first such snapshot and SHALL NOT replace it with later events. After delivery, same-document URL updates, clearing the input or replacing it SHALL NOT invalidate that snapshot. Completion SHALL still require the original document state in the captured window and tab; it SHALL NOT require that tab to be the current one, nor the chooser to have closed. Untrusted events or ownership changes before delivery SHALL NOT establish success.

#### Scenario: Application consumes the selected file immediately

- **WHEN** a page change handler clears or replaces the original input or updates its same-document URL after receiving the selected file
- **THEN** verification SHALL use the event-time metadata rather than the subsequent live FileList
- **AND** it SHALL NOT send another file action

#### Scenario: Input event precedes change

- **WHEN** the page consumes the file in its input handler before change fires
- **THEN** the earlier trusted input event SHALL preserve the delivery snapshot

#### Scenario: Delivered chooser remains briefly observable

- **WHEN** the original input has delivered matching file metadata and its sheet remains observable during closure
- **THEN** the command SHALL NOT send another confirmation, and SHALL wait up to about three seconds, within its time, for the sheet to disappear
- **AND** it SHALL succeed whether or not that is seen

---
### Requirement: Native upload rejects directory selectors
Native upload SHALL reject a webkitdirectory file input before opening a chooser and SHALL recheck its mode before further file actions. This command authorizes one regular file, not directory selection.

#### Scenario: Directory attribute is present or added before opening

- **WHEN** the selected input has webkitdirectory initially or gains it before click
- **THEN** the command SHALL refuse without opening that directory chooser

---
### Requirement: Native upload proves the selected path before confirmation

The native upload flow SHALL obtain bounded read-only native AX evidence for the exact requested regular-file path before dispatching its named initial confirmation. It SHALL bind the Safari CGWindowID, unique open-panel, explicit selected leaf and resolved file URL. It SHALL support the measured column, list and icon views, enforce time/node/depth/array limits, and reject missing, ambiguous, mismatched or unknown evidence without confirmation or HID fallback. Every authorization read, including the last selected-path read before confirmation, SHALL be followed by full window, tab, page, input, foreground, panel, clipboard and deadline checks unless a verified delivery receipt has moved the transaction into read-only completion. The last selected-path read and the checks after it SHALL NOT be older than two seconds when the button is pressed, which is looked at after the button was found, and the same holds for the checks before Paste. When they are older, when the last selected-path read got no answer in its 0.8 seconds, or when the button could not be read for the press, all of them SHALL be made again, five times in all, and after that the flow SHALL stop. Observed delivery SHALL enter a read-only completion phase without another confirmation.

#### Scenario: Selected file in a supported view

- **WHEN** a single explicitly selected leaf in ColumnView, ListView or IconView has a file-reference URL resolving to the requested hidden Unicode file
- **THEN** the flow SHALL permit at most one named confirmation after rechecking owner, deadline and clipboard

#### Scenario: Incomplete or conflicting selection evidence

- **WHEN** the AX traversal exceeds a bound, observes an unsupported view, multiple selections or a different file, for 3 seconds after Paste or in the last read before the press, or the window or the clipboard changed
- **THEN** the flow SHALL fail without dispatching confirmation

#### Scenario: Safari stops for a moment in the last check

- **WHEN** Safari answers the last questions before Paste or before the press so slowly that the first answer is older than two seconds, or gives no answer to the last look at the selection or at the button
- **THEN** all of them SHALL be asked again before anything is pasted or pressed

##### Example: another file in that time

- **GIVEN** the selected file was read, and Safari stops for 2.5 seconds after that
- **WHEN** the person has chosen another file by then
- **THEN** the second read finds it, and nothing is pressed

#### Scenario: Paste already delivered the file

- **WHEN** the trusted input/change snapshot records delivery before the named confirmation
- **THEN** the flow SHALL perform only read-only completion checks and SHALL NOT confirm again

---
### Requirement: Native upload worker accepts only a bound request

The internal worker SHALL accept a versioned bounded structured upload request, verify its parent executable and loaded image identity before UI access, and build only the fixed native upload script on the main thread. It SHALL NOT accept arbitrary script source. The parent SHALL retain clipboard ownership and enforce the existing subprocess watchdog and MCP process-group cancellation. Diagnostics and timing SHALL preserve the bounded stderr contract and existing element-not-found and timeout errors.

#### Scenario: Invalid internal request

- **WHEN** direct invocation, image mismatch, expired deadline or invalid request bounds are detected
- **THEN** the worker SHALL reject the request before it changes the clipboard or asks Safari for anything
- **AND** an expired deadline SHALL be reported as the timeout of the command, because the start of the worker took all of the time

#### Scenario: Worker completes or fails

- **WHEN** the bounded worker finishes, fails or times out
- **THEN** the parent SHALL restore its owned clipboard or preserve newer contents and SHALL report the original operation outcome without replay

#### Scenario: The command ends before its worker

- **WHEN** the command is killed or ended with Ctrl-C while the worker runs
- **THEN** the worker SHALL end at once, wherever it is

---
### Requirement: Native upload completion rejects page state forgery

After initialization with genuine browser intrinsics, direct changes to the page-visible transaction object, replacement of its global binding, or calls to exposed methods SHALL NOT produce an accepted completion receipt before a trusted matching delivery. The receipt SHALL be a fresh secret distinct from the discoverable state key, retained in a private closure and compared outside the page realm. Metadata observed through the captured native getters that differs from the expected metadata SHALL NOT release it. The receipt SHALL identify this observer's result, not an immutable event payload or byte identity. Earlier page capture listeners can replace the genuine FileList before observation; this case is outside the receipt's integrity guarantee. Query scripts, exposed function source and the caller that a page function can ask for SHALL NOT disclose it. An answer of the page that is none of the known ones SHALL be reported as no valid answer, and its text SHALL NOT be shown. Cleanup SHALL remove temporary state and listeners. This requirement SHALL NOT be interpreted as isolated-world execution against a page that replaced browser intrinsics before initialization.

#### Scenario: Forged state followed by cancellation

- **WHEN** page code changes or replaces the exposed state without a trusted matching delivery and the chooser is cancelled
- **THEN** the native flow SHALL reject the forged completion, including a plain OK response

#### Scenario: Correct delivery receipt

- **WHEN** the private listener receives a trusted delivery with the exact expected file metadata
- **THEN** its read function SHALL return the private receipt and the native flow SHALL accept only its exact match

#### Scenario: Wrong file or exposed method inspection

- **WHEN** the observer reads mismatched file metadata or page code inspects exposed function source
- **THEN** the private receipt SHALL remain unavailable

#### Scenario: Earlier capture listener replaces the genuine FileList

- **WHEN** a page capture listener registered earlier replaces the genuine FileList before the upload observer runs
- **THEN** the completion receipt SHALL represent the metadata visible to that observer and SHALL NOT be described as proof of the file bytes originally supplied by the browser
- **AND** native selected-path authorization SHALL remain independent of page receipt data

---
### Requirement: Native upload waits only on proven pending selection

The native selection reader SHALL distinguish MATCH, PENDING and UNAVAILABLE. PENDING SHALL require a supported native file view whose required bounded structure and selection-collection reads all succeed, at least one successful bounded selected-rows or selected-children collection read, and zero entries across those collections, followed by the existing owner and deadline checks. Missing or unreadable required attributes, selected groups without valid leaf evidence, different files, ambiguous selections, unsupported structure and exceeded bounds SHALL remain UNAVAILABLE, SHALL never lead to a confirmation, and SHALL stop the transaction when they last for 3 seconds before the first MATCH, or are the answer of the read before the press, while delivery remains unverified: the file dialog goes to the folder of the file and builds its list anew after Paste, and in that moment its selection cannot be read or is still the old one. An explicitly empty readable selection SHALL NOT be treated as evidence of a selected file.

After Paste, the command SHALL inspect its completion receipt or selected path immediately without an unconditional settle delay. It SHALL wait only for a proven PENDING selection, for an UNAVAILABLE one for at most 3 seconds without a PENDING one between, or for its existing PENDING completion receipt after the chooser disappears. Each observation SHALL preserve the original ownership, clipboard and monotonic deadline guards. Each wait SHALL request at most 100 ms and at most the original remaining time. The command SHALL NOT reset the deadline or repeat Paste, menu cancellation or confirmation while waiting. The immediate MATCH path SHALL reuse its first selected-path read and SHALL retain the second read before confirmation. Observed delivery SHALL enter the existing read-only completion phase.

#### Scenario: Immediate selected path or completed delivery

- **WHEN** the first post-Paste observation returns MATCH or a valid completed receipt
- **THEN** the command SHALL continue without a fixed settle sleep
- **AND** completed delivery SHALL NOT authorize another confirmation

#### Scenario: Empty readable selection becomes ready

- **WHEN** a supported view has an empty readable selection, later returns MATCH, and all ownership guards remain valid
- **THEN** the command SHALL perform bounded read-only rechecks using the original deadline and SHALL NOT repeat Paste

#### Scenario: Unknown evidence is not pending

- **WHEN** a selection read fails, exceeds a bound, encounters a selected group without a valid leaf, or observes a different or ambiguous file and no valid completion receipt has been observed
- **THEN** the command SHALL press nothing, and SHALL fail when that has lasted for 3 seconds before the first MATCH, or with the timeout when the original deadline comes first, rather than converting UNAVAILABLE to PENDING

#### Scenario: The selection is unclear for a moment

- **WHEN** the selection is UNAVAILABLE right after Paste and MATCH less than 3 seconds later, and all ownership guards remain valid
- **THEN** the command SHALL go on, with the second read before the confirmation as for any other MATCH, and SHALL NOT repeat Paste

##### Example: what follows from the answers

| Answers, one after another | The command |
| -------------------------- | ----------- |
| UNAVAILABLE, MATCH, and MATCH before the press | presses the button |
| UNAVAILABLE for 3 seconds | fails; nothing was pressed |
| MATCH, and UNAVAILABLE before the press | fails; nothing was pressed |

#### Scenario: Deadline or ownership expires while pending

- **WHEN** pending persists until the original deadline or the window, page, foreground or clipboard ownership changes
- **THEN** the command SHALL stop without another file action
- **AND** it SHALL succeed only when the last question to the page finds the delivery

#### Scenario: Selection changes before confirmation

- **WHEN** an earlier MATCH is followed by a nonmatching second selected-path read or a failed final ownership guard
- **THEN** the command SHALL refuse confirmation

---
### Requirement: Native upload rechecks delivery after final selection evidence

After the final native selected-path read, the command SHALL recheck completion ownership and read the transaction receipt before authorizing confirmation. A verified receipt SHALL enter read-only completion without another confirmation or confirmation announcement, including when the delivered input has been consumed, its same-document URL changed, or the former selected-path observation is no longer available. Explicit request-owner, deadline, clipboard or unknown protocol failures SHALL stop every further file action; when a receipt is available by then, the upload SHALL be reported as the success that it is ("Upload file via file dialog"). A pending receipt SHALL require full post-read ownership validation before confirmation. Any other receipt status or failed guard SHALL stop without a file action. This requirement SHALL NOT imply an atomic OS transaction.

#### Scenario: Owner changes during the final read

- **WHEN** tab, page, input or front-window ownership changes during the second selected-path read and delivery remains pending
- **THEN** post-read validation SHALL refuse confirmation

#### Scenario: Delivery arrives during the final read

- **WHEN** the final selected-path read is followed by a valid receipt and the page consumes its input or changes its same-document URL
- **THEN** the command SHALL skip confirmation and retain the existing read-only completion checks

#### Scenario: Late delivery metadata is invalid

- **WHEN** the post-read receipt reports a metadata mismatch
- **THEN** the command SHALL fail without confirmation

#### Scenario: Delivery outlives the selected-path observation

- **WHEN** the final native read reports PENDING or UNAVAILABLE but completion ownership is intact and the fresh private receipt verifies delivery
- **THEN** the command SHALL enter read-only completion without confirmation
- **AND** a pending receipt instead SHALL fail without restarting selection waits, unless the native read got no answer in its time: then the last checks SHALL be made again, five times in all

---
### Requirement: The window and its dialog are read without System Events

Once a native upload has started its worker, whether Safari is the frontmost application, which of its windows is in front, how many dialogs the window has, whether one of them has a dialog of its own, and which button confirms SHALL be read by the accessibility API or asked of Safari itself, and not by questions to System Events (#169): each of those took 70 to 160 ms on the Mac where it was measured, and an upload asks some fifty. The window SHALL be the one with the id of the target, wherever it stands. System Events SHALL be used for Safari's "Edit" menu only.

Safari can be busy for a moment, so what cannot be read SHALL be asked for again, five times in all. What still cannot be read SHALL be no answer: the worker SHALL then stop and do nothing further, as for a check that failed, and when the time of the upload is over by then, the error SHALL be the timeout. Only after the button was pressed or the page got the file, and when an error is worded, SHALL a dialog that cannot be read count as not known and stop nothing. It SHALL leave out none of the checks that "Upload command accepts full TargetOptions on all execution paths" asks for.

#### Scenario: The window and its dialog are read

- **WHEN** the worker asks about the window
- **THEN** it gets the answer for the window with that id

##### Example: what each question answers

- **GIVEN** window 902 in front of window 901, and in window 901 a page and a file dialog with the buttons "取消" and "上傳"
- **WHEN** the worker asks about window 901
- **THEN** it is not in front, it has one dialog, that has no dialog of its own, and the button is "上傳"
- **AND** window 902 has no dialog

##### Example: a panel in front of the window

- **GIVEN** a small panel of Safari in front of window 901, which is not a window with a page
- **WHEN** the worker asks whether window 901 is in front
- **THEN** it is, when Safari says that another window gets what is typed
- **AND** it is not, when the panel gets it, or Safari does not say which one does

##### Example: what cannot be read

- **GIVEN** a list of windows, a part of the window or a part of the dialog that gives no answer, no window with that id, or two
- **WHEN** the worker asks a question that needs it
- **THEN** there is no answer

##### Example: Safari is busy for a moment

| Answers to the same question | The worker |
| ---------------------------- | ---------- |
| none, none, "one dialog" | goes on |
| none, five times | stops, and says that the window could not be read |
| none, and then the time is over | stops with the timeout |

#### Scenario: The button of the file dialog

- **WHEN** the file is selected and the dialog is still open
- **THEN** the worker presses the one button with an exact name, once

##### Example: one named button

| Buttons in the dialog, or in a split group right in it | The button |
| ------------------------------------------------------ | ---------- |
| "取消" and one of "Open", "Upload", "打開", "開啟", "上傳" | that one |
| "取消" and "open", "Öpen", "Open…", "儲存", or one without a title | none |
| "Open" and "上傳" | none |
| "上傳" that is disabled | none, because it is disabled |

##### Example: no button

- **WHEN** there is no such button, or it is disabled
- **THEN** the upload stops, says which of the two it was, and presses nothing

##### Example: the press

- **WHEN** the button is about to be pressed
- **THEN** it is looked for again by the name that was read, and the time and the clipboard are looked at once more right before the press
- **AND** when it is another button by then, or one of these says no, nothing is pressed
- **AND** a press that Safari does not confirm counts as made, unless it is certain that it was not, and is never repeated; the page says whether it got the file

#### Scenario: Safari does not come to the front

- **GIVEN** macOS keeps another program in front, for example while it asks for a password
- **WHEN** Safari is not in front 10 seconds after it was asked to come there
- **THEN** the upload stops before the file field is clicked, and says that Safari did not come to the front, that nothing was clicked, and what to look for
- **AND** when the time of the upload is over before that, the error is the timeout
