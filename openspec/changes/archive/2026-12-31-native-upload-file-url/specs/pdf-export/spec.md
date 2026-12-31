## MODIFIED Requirements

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
