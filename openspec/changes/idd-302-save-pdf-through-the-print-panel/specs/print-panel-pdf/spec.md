## ADDED Requirements

### Requirement: Saving a page that printed itself

`dialog save-pdf <path>` SHALL save the page whose window shows the panel that prints as a PDF, through that panel, and SHALL print nothing (#302). It SHALL take the scope options of `dialog list`, and go on only when a complete inspection of that scope finds one dialog and it is the panel with the identifier `PDPrintPanel`. It SHALL know every control by its role and by an identifier that is the same in every language, and the "PDF" button, which has none, by its role and the description `PDF`; one that is missing or there twice SHALL end the command. The steps SHALL be these, and nothing else SHALL be pressed: the "PDF" button, the menu item `doSaveAsPDF:`, and, in the panel `save-panel` that is a sheet of this panel, `OKButton` after the name was written into `saveAsNameTextField` and read back. The button that prints, `PDPrint`, SHALL NOT be pressed on any path.

The command is passively interfering: it presses buttons in a panel of Safari, as `dialog dismiss` does. It SHALL NOT press a key, move the cursor, use the clipboard, activate Safari or raise a window, and needs no flag.

When a step does not come about, the command SHALL leave the panel as it was: it SHALL close the menu, which would otherwise keep Safari from answering anything, and cancel the panel that saves. The error SHALL say that nothing was saved and nothing printed, and which step it was; when the panel that saves could not be cancelled, it SHALL say that it is still open and how to cancel it. A look without an answer SHALL be repeated for a few seconds. Each look SHALL have a time limit.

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
| no panel `save-panel` opens | an open menu is closed |
| the name is not taken, or `OKButton` is missing or refuses | the panel that saves is cancelled |

##### Example: the panel that saves stays open

- **GIVEN** the name is not taken, and "取消" does not close the panel that saves
- **WHEN** the command ends
- **THEN** the error says that this panel is still open and names `dialog dismiss --cancel`

#### Scenario: A window without the panel

- **WHEN** the window shows another dialog, more than one, or another panel over the one that prints
- **THEN** nothing is pressed

##### Example: what it is instead

| The window has | The error says |
| -------------- | -------------- |
| a sheet without the identifier of the panel, or a second sheet | that it does not show the panel that prints, or more than that |
| a panel over the one that prints | that another panel is open over it |
| it is not there | that it could not be read |

### Requirement: The file that the panel saves

A panel that saves does not say in which folder it is, and takes no path as a name (measured, #302). So the command SHALL give the file a name that no other file has, `safari-browser-<UUID>`, and SHALL learn from macOS where a file of exactly that name came into being; it SHALL look into no folder for it. It SHALL copy the file to `<path>` through the path that checks a PDF and publishes it in one step, as `save-pdf` does, and then remove that one file. A file that is not a whole PDF yet SHALL be tried again until it has not changed for 10 seconds.

An existing destination SHALL be refused before anything is pressed, and again when the copy is published, unless `--force` is given. When the file cannot be checked or moved, it SHALL stay where it is, and the error SHALL give its path. When it is not found within 60 seconds, the error SHALL give its name, and SHALL NOT say that nothing was saved. The help SHALL say that the file is for a moment in the folder that was used last, which can be synced to a cloud service, and that a PDF can name the owner of the Mac as its author.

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

##### Example: how it is found

- **GIVEN** files named `other.pdf`, `x<name>.pdf` and `<name>.pdf.part` come into being as well
- **WHEN** `<name>.pdf` comes into being in some folder
- **THEN** that path is the one that is found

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
