# pdf-export Specification

## Purpose

Define native Safari PDF export, shared file-dialog navigation, explicit overwrite authorization and target selection.

## Requirements

### Requirement: Export page as PDF
The PDF command SHALL export through one native script to a unique private staging `.pdf` path, using the shared navigation generator, which types the path into the Go to Folder panel; since #101 no other command uses it. It SHALL use clipboard path entry, named enabled initial confirmation without Return fallback, and polling under one shared deadline.

What was in the clipboard SHALL be put back as soon as the panel for the path has closed, before the file is confirmed, or when a step before that fails. What was put back SHALL NOT be written a second time, because something new can be in the clipboard by then. When the script is stopped while the path is in the clipboard, at the time limit or because it was ended, stderr SHALL say that what was in it is lost (#549); a command that the person ends with Ctrl-C, or that is killed, says nothing more. What the script writes about the clipboard for this SHALL NOT be shown, in the error of a script that fails neither.

The command SHALL observe native sheet closure and verify a complete independent PDF snapshot before atomically publishing to the effective destination. No extension SHALL resolve to `.pdf`; an explicit extension SHALL be preserved. Success SHALL identify the actual published path, not merely indicate that Save was dispatched.

Replacement of a destination entry SHALL require `--overwrite` in addition to `--allow-hid`. Existing unauthorized destinations SHALL fail before GUI interaction; late unauthorized destinations SHALL fail through atomic no-replace. Authorized publication SHALL replace the entry without following a leaf symlink; directory and special-file targets SHALL be refused. A staging replacement or other additional native confirmation SHALL always be refused, even when final-destination overwrite is authorized.

The runner SHALL retain bounded escaped action traces after the subprocess completes, including failure and timeout, and SHALL retain the pre-GUI keyboard-control warning. It SHALL NOT replay a dispatched Save, native confirmation or uncertain publication.

#### Scenario: PDF export uses clipboard for path
- **WHEN** the user authorizes PDF export
- **THEN** the staging path is pasted through the shared navigation generator with clipboard restoration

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


#### Scenario: PDF export uses precise waits
- **WHEN** native dialog transitions or output creation are delayed
- **THEN** they are observed under the common deadline without a fixed one-shot completion assumption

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

The `pdf` command SHALL accept `--url <pattern>`, `--window <n>`, `--tab <n>`, and `--document <n>` targeting flags in addition to the existing `--allow-hid` requirement. When targeting flags are supplied, the system SHALL resolve the target through the native path resolver, after `--window <n>` was resolved to the window's id at command start (document-targeting, "Window number resolved to its id at command start"), and SHALL then run one export script that names the window `window id <id>` (document-targeting, "Window-level commands act on the window they resolved"). In its first Safari block that script SHALL, in this order: fail with no menu action sent when the window is no longer open; when the resolution names a tab, fail the same way when the window has no tab at that position, then read the page URL that every later check compares with, once, from that tab, make the URL check of document-targeting on what it read when the tab was found by its URL, and make the tab the window's current tab when it is not; when the resolution names no tab, read that URL from the window's current tab; raise the window; activate Safari. No separate AppleScript SHALL switch the tab. The checks the script makes before each later step compare the id of Safari's front window with `<id>` and the URL of its current tab with the URL read, and stop the export when either differs. When the command fails because its target was not found, or because a check failed before the script did anything (a document-not-found error, or a target-changed error that says nothing was done), it SHALL NOT print the advice to look for a save dialog that may still be open: none was opened. After any other failure it SHALL print that advice. From the end of the first Safari block on, also before the save sheet is on screen, a window that disappears or is no longer Safari's front window stops the script with the owner check's own error, which is not a document-not-found error and after which the advice is printed.

The `pdf` command SHALL NOT reject `--url`, `--tab`, or `--document` at validation time.

#### Scenario: pdf --url resolves to target window

- **WHEN** Safari has two windows, one showing `https://docs.example.com/`
- **AND** user runs `safari-browser pdf --url docs --allow-hid /tmp/docs.pdf`
- **THEN** the system SHALL resolve `--url docs` to the docs window index
- **AND** SHALL raise that window
- **AND** SHALL dispatch the PDF file-dialog keystroke sequence against that window

#### Scenario: pdf --document resolves via document collection

- **WHEN** Safari has three documents across two windows
- **AND** user runs `safari-browser pdf --document 3 --allow-hid /tmp/third.pdf`
- **THEN** the system SHALL identify which window owns the third document
- **AND** SHALL raise that window and dispatch the PDF dialog

#### Scenario: pdf --url with no match

- **WHEN** Safari has no window whose URL contains `xyz`
- **AND** user runs `safari-browser pdf --url xyz --allow-hid /tmp/out.pdf`
- **THEN** the system SHALL throw `documentNotFound` before dispatching any keystroke

#### Scenario: pdf names the window by its id from the first step of the export script

- **WHEN** user runs `safari-browser pdf --allow-hid --window 2 /tmp/out.pdf` and window 2 has id 5822 when the command starts
- **THEN** the export script checks that `window id 5822` exists, reads the URL of `current tab of window id 5822`, and raises `window id 5822`
- **AND** the script does not name `window 2`

##### Example: export script by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | First Safari block of the export script |
| --- | --- |
| `pdf --allow-hid --window 2 out.pdf` | the existence check on `window id 5822`; the URL of `current tab of window id 5822`; `set index of window id 5822 to 1`; `activate`; no statement about a tab |
| `pdf --allow-hid --url work.example/a2 out.pdf` | the existence check; the URL of `tab 2 of window id 5822`, read once, and the URL check on what was read; tab 2 is made current; the raise and `activate`, in that order |
| `pdf --allow-hid --url work.example --first-match out.pdf`, when tab 1 closes after the resolution and `https://work.example/a2` takes its position | the URL check fails: nothing is made current or raised |
| `pdf --allow-hid --url work.example/a1 out.pdf` | the existence check; the URL of `tab 1 of window id 5822`, read once, and the URL check on what was read; no tab is made current; the raise and `activate` |
| `pdf --allow-hid --window-id 5822 --tab-in-window 2 out.pdf` | the existence check; the check that the window has a tab 2; its URL is read; tab 2 is made current; the raise and `activate`, in that order; no URL check |
| `pdf --allow-hid --window-id 5822 --tab-in-window 2 out.pdf`, when window id 5822 has one tab by the time the script runs | the block ends with error number 9003 before anything is switched, raised or activated; the command fails with a document-not-found error whose pattern is `window id 5822 tab 2` |
| `pdf --allow-hid out.pdf` | unchanged: `set pdfWindowID to id of window 1` |
| `pdf --allow-hid --window 2 out.pdf`, when the script reports that window id 5822 is gone | the command fails with a document-not-found error whose pattern is `window 2 (window id 5822 at command start)` |

##### Example: save-dialog advice after a failed export

| The export failed with | Advice about a save dialog that may still be open |
| --- | --- |
| a document-not-found error | not printed |
| a target-changed error raised before any action | not printed |
| the owner check's own error, before or after the save sheet is on screen | printed |
| any other error: an AppleScript error, a timeout, a cancellation | printed |

`pdf` raises a target-changed error only before any action.


<!-- @trace
source: clipboard-path-input
updated: 2026-04-07
code:
-->
