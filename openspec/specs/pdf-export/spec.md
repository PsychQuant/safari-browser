# pdf-export Specification

## Purpose

Define native Safari PDF export, shared file-dialog navigation, explicit overwrite authorization and target selection.

## Requirements

### Requirement: Export page as PDF
`pdf` SHALL export through "Export as PDF…" in the File menu of Safari and the panel that saves, and SHALL find the menu item, the field for the name and the buttons by their identifiers, which do not depend on the language. Each step SHALL be an action of Accessibility. It SHALL NOT press a key, and SHALL NOT read or change the clipboard.

Safari takes the menu item only while it is in front. So the command SHALL read which application is in front, and one script SHALL then check the target and bring it forward; the item SHALL be pressed as soon as it is enabled and the target is the focused window of Safari; and then, whatever came of it, the front SHALL go back to that application, before the panel is answered. When the window was in no Space that was shown before, the front SHALL go back after the panel was answered, because such a window cannot be read once its Space is gone. It SHALL go back also when the script fails. It SHALL NOT go back when Safari was in front before, or when somebody has taken it from Safari since. When it cannot be given back, stderr SHALL say so.

Without the Accessibility permission, while a dialog is open in the window, or while another `pdf` or a native `upload` of the same user runs, the command SHALL fail before Safari comes to the front.

The panel SHALL get a file name that no other file has, with its extension, because the panel adds none. Right before "Save" is pressed, the address of the tab SHALL still be the one that the script read, and the name SHALL still be the one that was given. "Save" SHALL be pressed once. The file SHALL be found as `dialog save-pdf` finds it (print-panel-pdf), and be moved from the folder that was used last to a private staging path. A file that comes too late to be published SHALL stay where it is, and the error SHALL name it. When a step fails after the item was pressed, the panel SHALL be cancelled. The error SHALL say that one may still be open when none was seen after the press, or when it was not seen that it is closed. A command that is ended with Ctrl-C, or that is killed, does none of this, and the help SHALL say so.

The command SHALL verify a complete independent PDF snapshot before atomically publishing to the effective destination. No extension SHALL resolve to `.pdf`; an explicit extension SHALL be preserved. Success SHALL identify the actual published path, not merely indicate that Save was dispatched.

Replacement of a destination entry SHALL require `--overwrite` in addition to `--allow-hid`. Existing unauthorized destinations SHALL fail before GUI interaction; late unauthorized destinations SHALL fail through atomic no-replace. Authorized publication SHALL replace the entry without following a leaf symlink; directory and special-file targets SHALL be refused. No panel that asks to replace a file SHALL be answered, even when final-destination overwrite is authorized.

The command SHALL write its warning before Safari comes to the front. It SHALL NOT repeat an uncertain publication.

#### Scenario: Export without keys
- **WHEN** the user authorizes PDF export
- **THEN** the page is saved through the menu and the panel, no key is pressed, and the clipboard is as it was

##### Example: the steps

- **GIVEN** an editor in front, and a menu item that is enabled a moment after Safari came to the front
- **WHEN** `pdf` exports window id 42
- **THEN** in this order: Safari comes to the front, the item is pressed, the editor is in front again, the panel gets the name, the address is read, "Save" is pressed once; the file is at the staging path, and not in the folder of the panel any more

##### Example: a front that does not come back

- **GIVEN** an application that does not come to the front
- **WHEN** the item was pressed
- **THEN** stderr says that Safari may still be in front, and the export goes on

##### Example: a window in another Space

- **GIVEN** a window in a Space that was not shown, and one of which that is not known
- **WHEN** each is exported
- **THEN** for the first the front goes back after "Save" was pressed, or after the panel was cancelled, and for the second right after the item was pressed

#### Scenario: A step of the export that does not come about
- **WHEN** a step fails
- **THEN** the front goes back, no panel stays open unless the error says so, and nothing is published

##### Example: what is done and said

| What is wrong | The error says | Done after Safari came to the front |
| ------------- | -------------- | ----------------------------------- |
| the window shows a panel already | that it has to be answered first | the front goes back |
| there is no such item, it is never enabled, or another window is in front | that the item could not be used | the front goes back |
| the window cannot be read, as one that is full screen while Safari has others on the desktop | that | the front goes back |
| no panel comes | that one may still be open | the item is pressed, the front goes back |
| the panel does not take the name, or "Save" cannot be pressed | that | the same, and the panel is cancelled |
| the tab has another address, or does not answer | that | the same, and "Save" is not pressed |
| the panel cannot be cancelled | that it may still be open, and `dialog dismiss --cancel` | the same |

##### Example: a script that fails

- **GIVEN** a script that fails after Safari came to the front
- **WHEN** `pdf` runs it
- **THEN** the front goes back, and the error is the one of the script

##### Example: a panel that was not seen

- **GIVEN** a Safari that answers nothing after the press, and one that shows the panel after the wait for it is over
- **WHEN** `pdf` waits for the panel
- **THEN** the error says for both that it may still be open, and the second panel is cancelled

##### Example: a name that was changed

- **GIVEN** a person who writes another name into the panel while the address is read
- **WHEN** "Save" would be pressed
- **THEN** it is not pressed, and the panel is cancelled

##### Example: one at a time

- **GIVEN** a native upload or another `pdf` of the same user that is not over
- **WHEN** `pdf` runs
- **THEN** it fails before Safari comes to the front, and says what it waits for

##### Example: a file that comes late

- **GIVEN** a file that comes when there is no time left to publish it
- **WHEN** it is found
- **THEN** it stays in the folder of the panel, and the error names its path

#### Scenario: Existing destination without authorization
- **WHEN** the effective destination exists and overwrite is absent
- **THEN** the command refuses before GUI interaction

#### Scenario: Destination appears after preflight
- **WHEN** the effective destination is created after preflight and overwrite is absent
- **THEN** publication refuses atomically without changing that entry

#### Scenario: Authorized replacement
- **WHEN** allow-hid and overwrite are supplied and a complete snapshot is ready
- **THEN** the command atomically replaces the validated destination entry
- **AND** Safari does not write directly to the published inode

#### Scenario: PDF export requires --allow-hid

- **WHEN** `pdf` runs without `--allow-hid`
- **THEN** it fails before anything is done, and stderr suggests the command with it

##### Example: what is suggested

- **GIVEN** `pdf --profile Work page.pdf`
- **WHEN** it runs
- **THEN** stderr says to run the same command again with `--allow-hid`, and prints no command without the flags that name the window (#570)

---
### Requirement: PDF export command accepts full TargetOptions

The `pdf` command SHALL accept `--url <pattern>`, `--window <n>`, `--tab <n>`, and `--document <n>` targeting flags in addition to the existing `--allow-hid` requirement. When targeting flags are supplied, the system SHALL resolve the target through the native path resolver, after `--window <n>` was resolved to the window's id at command start (document-targeting, "Window number resolved to its id at command start"), and SHALL then run one script that names the window `window id <id>` (document-targeting, "Window-level commands act on the window they resolved"). That script SHALL, in this order: fail before anything is done when the window is no longer open; when the resolution names a tab, fail the same way when the window has no tab at that position, then read the page URL that the later check compares with, once, from that tab, make the URL check of document-targeting on what it read when the tab was found by its URL, and make the tab the window's current tab when it is not; when the resolution names no tab, read that URL from the window's current tab; raise the window; activate Safari. No separate AppleScript SHALL switch the tab. From then on the window is known by the id that the script answers: the menu item is pressed only while that window is the focused one, and the panel is looked for in that window alone. When the command fails because its target was not found, or because a check failed before the script did anything (a document-not-found error, or a target-changed error that says nothing was done), it SHALL say nothing about a panel: none was opened.

The `pdf` command SHALL NOT reject `--url`, `--tab`, or `--document` at validation time.

#### Scenario: pdf --url resolves to target window

- **WHEN** Safari has two windows, one showing `https://docs.example.com/`
- **AND** user runs `safari-browser pdf --url docs --allow-hid /tmp/docs.pdf`
- **THEN** the system SHALL resolve `--url docs` to the docs window index
- **AND** SHALL raise that window
- **AND** SHALL export through the panel of that window

#### Scenario: pdf --document resolves via document collection

- **WHEN** Safari has three documents across two windows
- **AND** user runs `safari-browser pdf --document 3 --allow-hid /tmp/third.pdf`
- **THEN** the system SHALL identify which window owns the third document
- **AND** SHALL raise that window and export through its panel

#### Scenario: pdf --url with no match

- **WHEN** Safari has no window whose URL contains `xyz`
- **AND** user runs `safari-browser pdf --url xyz --allow-hid /tmp/out.pdf`
- **THEN** the system SHALL throw `documentNotFound` before Safari comes to the front

#### Scenario: pdf names the window by its id from the first step of the export script

- **WHEN** user runs `safari-browser pdf --allow-hid --window 2 /tmp/out.pdf` and window 2 has id 5822 when the command starts
- **THEN** the export script checks that `window id 5822` exists, reads the URL of `current tab of window id 5822`, and raises `window id 5822`
- **AND** the script does not name `window 2`

##### Example: export script by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | What the script asks Safari |
| --- | --- |
| `pdf --allow-hid --window 2 out.pdf` | the existence check on `window id 5822`; the URL of `current tab of window id 5822`; `set index of window id 5822 to 1`; `activate`; no statement about a tab |
| `pdf --allow-hid --url work.example/a2 out.pdf` | the existence check; the URL of `tab 2 of window id 5822`, read once, and the URL check on what was read; tab 2 is made current; the raise and `activate`, in that order |
| `pdf --allow-hid --url work.example --first-match out.pdf`, when tab 1 closes after the resolution and `https://work.example/a2` takes its position | the URL check fails: nothing is made current or raised |
| `pdf --allow-hid --url work.example/a1 out.pdf` | the existence check; the URL of `tab 1 of window id 5822`, read once, and the URL check on what was read; no tab is made current; the raise and `activate` |
| `pdf --allow-hid --window-id 5822 --tab-in-window 2 out.pdf` | the existence check; the check that the window has a tab 2; its URL is read; tab 2 is made current; the raise and `activate`, in that order; no URL check |
| `pdf --allow-hid --window-id 5822 --tab-in-window 2 out.pdf`, when window id 5822 has one tab by the time the script runs | the block ends with error number 9003 before anything is switched, raised or activated; the command fails with a document-not-found error whose pattern is `window id 5822 tab 2` |
| `pdf --allow-hid out.pdf` | unchanged: `set pdfWindowID to id of window 1` |
| `pdf --allow-hid --window 2 out.pdf`, when the script reports that window id 5822 is gone | the command fails with a document-not-found error whose pattern is `window 2 (window id 5822 at command start)` |

`pdf` raises a target-changed error only before any action.
