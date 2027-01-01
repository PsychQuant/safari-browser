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
- **THEN** the output names the steps, and says that Safari is all it needs

##### Example: no dialog

- **GIVEN** a macOS that can give Accessibility for single applications
- **WHEN** `setup` requests Accessibility
- **THEN** the output says that no dialog is shown, and names "+", the list of recent requests and the button that chooses applications
