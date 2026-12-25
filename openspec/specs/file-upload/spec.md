# file-upload Specification

## Purpose

TBD - created by archiving change 'phase2-advanced-features'. Update Purpose after archive.

## Requirements

### Requirement: Upload file via file dialog

The system SHALL put the file into the page through JavaScript (DataTransfer) by default, whatever permissions it has. It SHALL use the native macOS file dialog only with `--native` or `--allow-hid`, because the dialog brings Safari to the front and takes the keyboard (#494). `--js` together with one of these two SHALL be a usage error, because they name different ways.

The native file dialog path SHALL:
1. Use clipboard paste (`Cmd+V`) instead of `keystroke` for path input
2. Save the user's clipboard content before the paste, and put it back as soon as the panel for the path has closed, before the file is confirmed, or when a step before that fails. What was put back SHALL NOT be written a second time, because something new can be in the clipboard by then. When the script is stopped while the path is in the clipboard, at the time limit or because it was ended, stderr SHALL say that what was in it is lost (#549); a command that the person ends with Ctrl-C, or that is killed, says nothing more. What the script writes about the clipboard for this SHALL NOT be shown, in the error of a script that fails neither
3. Use `repeat until exists` polling instead of fixed `delay` for all dialog state transitions
4. Click the one button of the dialog that is named Open, Upload, Save, 打開, 開啟, 上傳 or 儲存. macOS writes the last four in Traditional Chinese; in another language the command fails. When there is none, more than one, or it is disabled, the command SHALL fail, and SHALL NOT send a Return in its place

When the click on the file field gets no answer in time, with a daemon too, or the script that drives the dialog runs into the time limit (`--timeout`), what the dialog did is not known. The error SHALL stay the timeout, except when the click ran out of the time limit of its program and the check that follows sees a dialog in that window: what blocks the page is known then, for example an alert that the page opens in the click, and the error names it, as for every command. With a daemon the error stays, because it says that the click may have been carried out (`blocking-dialog-probe`); a line of its own names the dialog that is seen, and what follows is said too, since that check can take the file dialog for one of the page. In every case but that exception stderr SHALL say which of the two it was, that the file dialog may be open, to close it with Esc before another try, and how to finish by hand (#518). A step before the click that runs out of time SHALL NOT say anything of a dialog.

The `--js` flag names the default and SHALL be kept for scripts that give it. `--allow-hid` SHALL mean the same as `--native`. In the rest of this specification a `--js` upload is one through JavaScript, also when the flag was not given; only `--frame` asks for the flag itself.

A `--js` upload SHALL send only a regular file, also when it is reached through a symbolic link, with and without `--frame`. A pipe, a device or a folder, and a file that cannot be read, SHALL be refused with an error that says which it is and exit status 1, as for a file that does not exist (one above the 10 MB limit is refused for its size first, as a usage error), without waiting for a pipe that nobody writes to, and nothing SHALL be sent to the page. The path in such an error SHALL be written as the requirement "Upload into a file field inside a frame of the page" says for the lines of `--frame`, with and without `--frame`: a control character as `\u{…}`, and a `\u{` of the path itself with its backslashes doubled.

When using the `--js` path without `--frame`, the system SHALL check `window.location.href` every 10 chunks (not every chunk) to detect page navigation, comparing only the portion before the `#` fragment. On navigation detection, the system SHALL try to remove the chunk buffer before aborting. The error SHALL show the old and new URLs redacted as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says, and SHALL say so when the two look the same once redacted. With `--frame` the address is not compared: the field and its document, which the buffer holds, take the place of the check ("Upload into a file field inside a frame of the page"), and the error shows no URL.

Each `--js` upload SHALL collect its chunks in a buffer of its own in the page, a slot as the js-execution requirement on result slots describes it, so that uploads on one page at the same time do not read, empty or remove each other's chunks. When the page does not answer that the buffer was made, the command SHALL fail before it sends a chunk. Before the file is put in the field, the system SHALL check for each chunk that it reached the page; when one is missing, the command SHALL fail with that reason, also when the field is missing, and leave the field as it was. A chunk that is sent twice SHALL NOT stand in for one that is missing. When the upload succeeds, the chunks SHALL be dropped and the buffer removed; a page that made the buffer permanent keeps an empty one. When the upload fails, the system SHALL try to remove it, except after a timeout, that of a request to a daemon included, and except when the upload failed because Safari has no tab in front any more. The removal, and nothing else of the upload, is owed to the page (requirement "A request whose client is gone is cancelled" of `persistent-daemon`): a daemon in which it waits for longer than the command does runs it all the same. This holds with `--frame` too. For a target that names a tab (a URL flag, `--document`, `--tab` or `--tab-in-window`), the attempt goes to the place in which the last script of the upload that answered ran, whatever address that place shows now, and the target SHALL NOT be looked up again for it, because that lookup can wait in a daemon for longer than the command does, and the removal would then not be sent. Two cases are looked up again: when no script of the upload has answered and the target was not a fixed tab from the start (a URL flag with `--first-match`, any target with `--profile`, and `--window` or `--window-id` with `--tab-in-window` are, when the id of the window could be read), and when the window of the tab had no id that could be read. That lookup belongs to the removal, which could not reach the page without it. When the tab is gone, the windows that are listed for the error message are not owed to the page either. For a target that names only a window, the attempt goes to the tab that is the current one of that window by then, as every script of such an upload does; with `--profile` alone that is the window that was found at the start. Without a target and without `--profile`, the id of the front window is read first, and that read belongs to the removal; what is asked for the error message, when nothing is in front by then, does not. When another page is at that place, also because the tab was moved, the buffer stays where it is, and nothing else is removed: its name is its own. A buffer that stays, also because the process was killed, is reclaimed as any other slot is. That reclaim also removes the buffer of an upload that stood still for more than 600000 milliseconds of page time. When the buffer is gone at the last step, the command SHALL fail, say that the data is not in the page and what may have happened, and leave the field as it was.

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
- **THEN** the system uses native file dialog with clipboard path input, completing in under 2 seconds of keyboard control

#### Scenario: Upload without a flag goes through JavaScript

- **WHEN** user runs `safari-browser upload "input[type=file]" "/path/to/file"`
- **THEN** the file is put in through JavaScript

##### Example: whatever permissions there are

- **GIVEN** a small file, and Accessibility granted or not
- **WHEN** `upload` runs without `--js`, `--native` and `--allow-hid`
- **THEN** no script opens a file dialog, activates Safari or raises a window, and the way the file goes in does not depend on what is granted

#### Scenario: The time runs out in the file dialog

- **WHEN** the click on the file field, or the script that drives the file dialog, does not end within its time limit
- **THEN** the command fails with the timeout, and stderr says what to do about the dialog, unless the error names a dialog that is seen

##### Example: what is said then

| What fails, and with what | The error | On stderr, that the dialog may be open |
| --- | --- | --- |
| the dialog script, with the time limit of 60 s | `Process timed out after 60 seconds: /usr/bin/osascript` | yes |
| the click, with a time limit or that of a request to a daemon | that | yes |
| the dialog script, with `File dialog did not appear within 10 seconds` | that, and how to recover | no |
| the dialog script, with `Safari lost focus after activate` | that | no |
| the click, because the connection to a daemon broke | that | no |
| the click, because there is no such field | that | no |

##### Example: a dialog of the page in the click

- **GIVEN** no daemon, and a file field whose click opens an alert with the text `Which kind of file?`
- **WHEN** the click gets no answer in time, and the check that follows sees that alert
- **THEN** the error says that this dialog blocks the tab, and stderr says nothing of the file dialog
- **AND** when the check sees none, the error is the timeout and stderr says that the file dialog may be open

##### Example: a dialog of the page in the click, with a daemon

- **GIVEN** the same field, and a click that a daemon carries out
- **WHEN** the daemon does not answer in time, and the check that follows sees that alert
- **THEN** the error is that of the daemon, which does not know whether the click was carried out
- **AND** stderr has a line that names the dialog, and says that the file dialog may be open

#### Scenario: Clipboard preserved during upload

- **WHEN** user has text "important data" in clipboard and runs `upload --native`
- **THEN** after upload completes, the clipboard contains "important data" (restored)

##### Example: when it is put back

| What happens | In the clipboard when the file is confirmed | At the end |
| ------------ | ------------------------------------------- | ---------- |
| all goes well | what was there | what was there |
| the person copies something, and then the button is missing | what was there | what the person copied |
| Safari is not in front when the keys would be sent | not reached | what was there; it was never written |

##### Example: when a step after that fails

- **GIVEN** a dialog without a button to confirm the file
- **WHEN** the script fails there
- **THEN** the error says that, and has no line about the clipboard

##### Example: when the time is over

- **GIVEN** a panel for the path that does not close
- **WHEN** `--timeout` ends the script
- **THEN** the error is the timeout, and stderr says that the path was in the clipboard and that what was there before is lost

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

---
### Requirement: Upload command accepts full TargetOptions on all execution paths

The `upload` command SHALL accept `--url <pattern>`, `--window <n>`, `--tab <n>`, and `--document <n>` targeting flags regardless of whether the execution path is `--js` (JavaScript DataTransfer) or `--native` / `--allow-hid` (System Events keystrokes). When targeting flags are supplied alongside `--native` or `--allow-hid`, the system SHALL resolve the target to a physical window index via the native path resolver, switch to the target tab if needed, raise that window to the front, and dispatch the file-dialog keystroke sequence against the resolved window.

The `upload` command SHALL NOT reject `--url`, `--tab`, or `--document` at validation time when `--native` or `--allow-hid` is also specified.

#### Scenario: upload --native --url resolves to target window

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/`
- **AND** user runs `safari-browser upload --native "input[type=file]" "/tmp/audio.mp3" --url plaud`
- **THEN** the system SHALL resolve `--url plaud` to the plaud window index
- **AND** SHALL raise the plaud window to the front
- **AND** SHALL perform the clipboard-paste file-dialog keystroke sequence against that window

#### Scenario: upload --native --url fails for non-matching pattern

- **WHEN** Safari has no window whose URL contains `xyz`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url xyz`
- **THEN** the system SHALL throw `documentNotFound` with `pattern: "xyz"` and the available document URLs
- **AND** SHALL NOT attempt any keystroke dispatch

#### Scenario: upload --native --url fails for ambiguous pattern

- **WHEN** Safari has two plaud windows with URLs `https://web.plaud.ai/file/a` and `https://web.plaud.ai/file/b`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL throw `ambiguousWindowMatch` listing both matches
- **AND** SHALL NOT attempt any keystroke dispatch

---
### Requirement: Upload command preserves 10 MB JS hard cap under targeting flags

The system SHALL enforce the existing 10 MB hard cap on `--js` execution path (established by #24) regardless of targeting flags. An upload without `--native` and `--allow-hid` takes that path, so the cap holds for it too; the error SHALL name `--native`, and say that it needs Accessibility and brings Safari to the front (#494). The command that the error suggests SHALL have the selector and the file as it was given, each as one word in single quotes and behind `--`, so that it means the same when it is copied into sh, bash or zsh, whatever the file is called; one with a control character in it, such as a line break, SHALL be left out for the word `SELECTOR` or `FILE`, and the pattern of the tab is the word `PATTERN`; a shell reads a name in `<` and `>` as a redirection (#552).

#### Scenario: A large file without --native is refused

- **WHEN** user runs `safari-browser upload "input" "/tmp/131MB.mp3" --url plaud` without `--native` and `--allow-hid`
- **THEN** the command fails before anything is sent to Safari, and the error names `--native`

#### Scenario: A command that an error suggests

- **WHEN** the error of a file above 10 MB suggests `safari-browser upload --native …`
- **THEN** a shell that reads the line gets exactly the selector and the file that were given, and runs nothing of them

##### Example: a name with quotes and a command in it

- **GIVEN** the selector `input[name="f"]` and a file that is called `$(printf x)`, followed by a backtick, a `"`, a `'` and a backslash
- **WHEN** the line is given to `/bin/sh`
- **THEN** its words are `upload`, `--native`, `--url`, the pattern, `--`, the selector and the name of the file, as they were given; for a name with a line break the line has `FILE`, and for a selector with one `SELECTOR`

##### Example: names that a reader of whole characters gets wrong

- **GIVEN** a file that is called `x'` with a combining accent behind the quote, followed by `;echo INJECTED;'`, and one that is called `-big.bin`
- **WHEN** the line is given to `/bin/sh`, and its words to the command
- **THEN** nothing is run but the command, and it gets the two names as they are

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
