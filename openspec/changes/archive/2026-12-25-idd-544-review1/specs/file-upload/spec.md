## MODIFIED Requirements

### Requirement: Upload command preserves 10 MB JS hard cap under targeting flags

The system SHALL enforce the existing 10 MB hard cap on `--js` execution path (established by #24) regardless of targeting flags. An upload without `--native` and `--allow-hid` takes that path, so the cap holds for it too; the error SHALL name `--native`, and say that it needs Accessibility and brings Safari to the front (#494). The command that the error suggests SHALL have the selector and the file as it was given, each as one word in the single quotes of the shell and behind `--`, so that it means the same when it is copied, whatever the file is called; one with a control character in it, such as a line break, SHALL be left out for `<selector>` or `<file>` (#552).

#### Scenario: A large file without --native is refused

- **WHEN** user runs `safari-browser upload "input" "/tmp/131MB.mp3" --url plaud` without `--native` and `--allow-hid`
- **THEN** the command fails before anything is sent to Safari, and the error names `--native`

#### Scenario: A command that an error suggests

- **WHEN** the error of a file above 10 MB suggests `safari-browser upload --native …`
- **THEN** a shell that reads the line gets exactly the selector and the file that were given, and runs nothing of them

##### Example: a name with quotes and a command in it

- **GIVEN** the selector `input[name="f"]` and a file that is called `$(printf x)`, followed by a backtick, a `"`, a `'` and a backslash
- **WHEN** the line is given to `/bin/sh`
- **THEN** its words are `upload`, `--native`, `--url`, the pattern, `--`, the selector and the name of the file, as they were given; for a name with a line break the line has `<file>`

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
