## ADDED Requirements

### Requirement: Accessibility is read and asked for Safari

Where macOS can give Accessibility for single applications (27.3 and later), safari-browser SHALL ask whether it has it for Safari, by name, and SHALL request it for Safari and for no other application: the answer about all applications is yes there as soon as any one is allowed. On an earlier macOS, which has one answer for all, it SHALL use that one.

#### Scenario: Accessibility for one application

- **WHEN** a run on macOS 27.3 or later reads whether it has Accessibility
- **THEN** the question names Safari

##### Example: the name of Safari

- **GIVEN** a macOS that knows the option for a target application, and one that does not
- **WHEN** the options of the question are built
- **THEN** they name `com.apple.Safari` for the first, and no application for the second

---
### Requirement: setup tells the person where to give Accessibility

Where the request raises no dialog, `setup` SHALL say so, and SHALL name the steps in System Settings that give Accessibility for Safari alone. It SHALL NOT say there that a dialog will appear.

#### Scenario: setup says where the person gives Accessibility

- **WHEN** `setup` requests Accessibility on macOS 27.3 or later
- **THEN** the output names the steps, and says what Safari alone is enough for

##### Example: no dialog

- **GIVEN** a macOS that can give Accessibility for single applications
- **WHEN** `setup` requests Accessibility
- **THEN** the output says that no dialog is shown, and names "+", the list of recent requests and the button that chooses applications

---
### Requirement: A command that needs the file dialog stops when Accessibility does not cover it

The dialog that chooses or saves a file belongs to a process of macOS and not to Safari. `upload --native`, `pdf` and `dialog save-pdf` SHALL ask whether Accessibility covers that process. When it covers Safari and not that process, they SHALL fail before the page, its tab, the clipboard or any dialog is touched, and SHALL say what is missing. `setup --check` SHALL say when Accessibility was given for Safari alone, and so SHALL the error of a dialog inspection that is not complete.

#### Scenario: A dialog that is not Safari's own

- **WHEN** one of these commands runs with Accessibility for Safari alone
- **THEN** it fails, and no dialog is open afterwards

##### Example: Accessibility for Safari alone

- **GIVEN** a run with Accessibility for Safari, and not for the process that draws the dialog
- **WHEN** `dialog save-pdf` starts
- **THEN** the error says that nothing was done, and names `setup --check`
