# print-panel-pdf Specification

## Purpose

TBD - created by archiving change 'idd-302-save-pdf-through-the-print-panel'. Update Purpose after archive.

## Requirements

### Requirement: Saving a page that printed itself

`dialog save-pdf <path>` SHALL save the page whose window shows the panel that prints as a PDF, through that panel, and SHALL print nothing (#302). It SHALL take the scope options of `dialog list`, and go on only when a complete inspection of that scope finds one dialog and it is the panel with the identifier `PDPrintPanel`. It SHALL know every control by its role and by an identifier that is the same in every language, and the "PDF" button, which has none, by its role and the description `PDF`; one that is missing or there twice SHALL end the command. The steps SHALL be these, and nothing else SHALL be pressed: the "PDF" button, the menu item `doSaveAsPDF:`, and, in the panel `save-panel` that is a sheet of this panel, `OKButton` after the name was written into `saveAsNameTextField` and read back. The button that prints, `PDPrint`, SHALL NOT be pressed on any path.

The command is passively interfering: it presses buttons in a panel of Safari, as `dialog dismiss` does. It SHALL NOT press a key, move the cursor, use the clipboard, activate Safari or raise a window, and needs no flag.

When a step does not come about after the "PDF" button was pressed, the command SHALL put the panel back as it was: it SHALL close the menu, which would otherwise keep Safari from answering anything, and cancel the panel that saves, also one that opens late, and SHALL try this for 5 seconds until it sees the window with no menu and nothing over the panel; when the panel that saves was asked for and not seen, it SHALL see it like that for 2 seconds, because it can open now. It SHALL do so also when the command was cancelled. No other panel SHALL be cancelled. The error SHALL say that nothing was saved and nothing printed, and which step it was; when the window was not seen like that, it SHALL say that the menu or a panel may still be open and what to do. A look without an answer SHALL be repeated for 5 seconds, and for the panel that saves 10 seconds. Each look SHALL have a limit of one second. A command that is stopped from outside can leave the menu or the panel open, and the help SHALL say so.

The listing of the panel that prints SHALL name this command, with the window id when a scope was given.

#### Scenario: A page that printed itself

- **WHEN** window 42 shows the panel that prints and `dialog save-pdf <path> --window-id 42` runs
- **THEN** the PDF is at `<path>`, nothing was printed, and the panel is gone

##### Example: the steps

- **GIVEN** the panel as macOS 27.4 has it
- **WHEN** the command runs
- **THEN** what it does is, in this order: press `PDF`, press `doSaveAsPDF:`, write the name, press `OKButton`

##### Example: a look without an answer

- **GIVEN** Safari does not answer the first three looks
- **WHEN** the command runs
- **THEN** the page is saved
- **AND** when Safari answers none, nothing is pressed and the error says that the window could not be read

##### Example: what the command takes

- **WHEN** it runs with `--window-id 42 --force --json`
- **THEN** standard output is a JSON object with `path`, `size`, `pages`, `source` (`print-panel`) and `window_id`
- **AND** without a path, or with an empty one, it is a usage error

#### Scenario: A step that does not come about

- **WHEN** a control is missing, refuses, or what it should open does not open
- **THEN** nothing is saved or printed, and the panel is as it was

##### Example: what is left open

| What does not work | Done after it |
| ------------------ | ------------- |
| there is no "PDF" button, or there are two | nothing |
| the menu opens without `doSaveAsPDF:`, or the item refuses | the menu is closed |
| no panel `save-panel` opens within 10 seconds | an open menu is closed; one that opens in the next 2 seconds is cancelled |
| another panel opens | nothing, and the error says that it may still be open |
| the name is not taken, or `OKButton` is missing or refuses | the panel that saves is cancelled |

##### Example: what may stay open

- **GIVEN** the name is not taken and "取消" does not close the panel that saves, or the menu has no item that saves and does not close, or it cannot be read
- **WHEN** the command ends
- **THEN** it has tried for 5 seconds, and the error says that the menu or a panel may still be open, names `dialog dismiss --cancel` for one that saves, and leaves any other to the person
- **AND** when the person closed both panels in the meantime, it does not say that

#### Scenario: A window without the panel

- **WHEN** the window shows another dialog, more than one, or another panel over the one that prints
- **THEN** nothing is pressed

##### Example: what it is instead

| The window has | The error says |
| -------------- | -------------- |
| a sheet without the identifier of the panel, or a second sheet | that it does not show the panel that prints, or more than that |
| a panel that saves over the one that prints | that another panel is open over it |
| another sheet over the one that prints, such as an alert | what `dialog dismiss` says of two dialogs, or of a window that could not be read whole |
| it is not there | that it could not be read |

##### Example: what the command does with it

- **GIVEN** the panel that prints, a panel that saves over it, a file chooser, an alert, no dialog, or a window that cannot be read whole
- **WHEN** the command looks at the window
- **THEN** it goes on with the first two, of which the second is refused before anything is pressed, and ends with an error for the others
- **AND** when a file is at `<path>` and `--force` is not given, Safari is asked nothing

---
### Requirement: The file that the panel saves

A panel that saves does not say in which folder it is, and takes no path as a name (measured, #302). So the command SHALL give the file a name that no other file has, `safari-browser-<UUID>`, and SHALL learn from the file events of macOS where a file of exactly that name came into being; it SHALL look into no folder for it. When very many files change at once macOS leaves events out and says only that it did (measured). So from 2 seconds after it began to watch, while no event told of a file or when events were left out, it SHALL ask Spotlight for exactly that name as well, once a second and for at most 2 seconds each time. A file that only Spotlight knows SHALL count as an event that was left out, and the search SHALL be made once more before a file is removed. Of several places it SHALL take the first where a regular file still is. It SHALL copy the file to `<path>` through the path that checks a PDF and publishes it in one step, as `save-pdf` does, and then remove it, also when it was moved meanwhile, but only when it is the same file with the same size and time of change, and no other file of the name is known to be there: another program, such as one that syncs the folder, can have made a copy, and which one that is cannot be known. What is not removed SHALL be named on standard error, and only what is there. A file that is not a whole PDF yet SHALL be tried again until it has not changed for 10 seconds.

An existing destination SHALL be refused before anything is pressed, and again when the copy is published, unless `--force` is given. When the file cannot be checked or moved, or is not whole after 60 seconds, it SHALL stay where it is, and the error SHALL give its path. When none is found within 60 seconds, the error SHALL give its name and say that the panel that saves can still be open, and SHALL NOT say that nothing was saved. The help SHALL say that the file is for a moment in the folder that was used last, which can be synced to a cloud service, and that a PDF can name the owner of the Mac as its author.

#### Scenario: The file of the panel

- **WHEN** the panel has saved the file
- **THEN** it is at `<path>` and no longer in the folder that was used last

##### Example: one that does not come

- **GIVEN** no file of that name appears
- **WHEN** 60 seconds are over
- **THEN** the error names the file and says to look at Safari before trying again

##### Example: one that is still being written

- **GIVEN** the first half of a PDF of 3 pages, and the whole of it a moment later
- **WHEN** the command takes it
- **THEN** the PDF at `<path>` has 3 pages

##### Example: one that is no PDF, or cannot be moved

- **GIVEN** the file is no PDF, or a file came into being at `<path>` in the meantime
- **WHEN** the command ends
- **THEN** the file is where the panel saved it, the error gives that path, and what is at `<path>` is as it was

##### Example: one that never becomes whole

- **GIVEN** a file that is still growing after 60 seconds
- **WHEN** the command ends
- **THEN** the error gives its path and says that it was not seen to be whole in time
- **AND** when the command was cancelled after "Save", it gives the path and says that

##### Example: another file of that name

- **GIVEN** a second file of the name came into being in another folder
- **WHEN** the first one was copied to `<path>`
- **THEN** both files are still there, and standard error names both
- **AND** a place where no file is any more, and another path to the same file, do not count

##### Example: when macOS does not tell of it

- **GIVEN** no event tells of the file
- **WHEN** it is looked for every 0.2 seconds
- **THEN** Spotlight is asked after 2 seconds and then once a second, until a file of exactly that name is known
- **AND** when events were left out, or only Spotlight knew the file, it is asked also then, and again before the file is removed
- **AND** a search that does not answer is given up

##### Example: one that changes after it was copied

| Between the copy and the removal | Removed | Named on standard error |
| -------------------------------- | ------- | ----------------------- |
| it was written again, with another size or time | no | it |
| another file took its place | no | it |
| it was moved | yes, where it is now | nothing |
| it was removed | | nothing |

##### Example: how it is found

- **GIVEN** files named `other.pdf`, `x<name>.pdf` and `<name>.pdf.part` come into being as well
- **WHEN** `<name>.pdf` comes into being in some folder
- **THEN** that path is the one that is found
- **AND** when a second file of the name comes into being in another folder, both are, in that order

---
### Requirement: The printer of the panel

`dialog list --printer` SHALL add the printer that the panel that prints has, read from the control `PDPrintersPopup`, or say that it could not be read. Without the option the printer SHALL NOT be read or shown: its name can have an address of the network in it. For any other dialog, and without one, the command SHALL say on standard error that there is no printer.

#### Scenario: The printer

- **WHEN** window 42 shows the panel that prints, with the printer "Office (10.0.0.9)"
- **THEN** only `dialog list --printer` shows that name

##### Example: what is read

- **GIVEN** the panel, a window without it, and a panel without that control
- **WHEN** the printer is read
- **THEN** it is "Office (10.0.0.9)" for the first and unknown for the others, and nothing is pressed

##### Example: the command

- **WHEN** the panel is listed without `--printer`
- **THEN** the listing says that the printer was not read, and names `dialog save-pdf`
- **AND** with `--printer` it has the line `printer: "Office (10.0.0.9)"`, and the note no longer names the printer
