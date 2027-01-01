# permission-attribution Specification

## Purpose

TBD - created by archiving change 'idd-400-own-grant'. Update Purpose after archive.

## Requirements

### Requirement: The own grant is used only when it loses nothing

macOS answers a permission check for the process it holds responsible, usually the app that a run was started from. When that process has no Accessibility, a run SHALL use the permissions that were given to safari-browser itself, if these have Accessibility, the right to control Safari and Full Disk Access, and also Screen Recording when the other process has it. Full Disk Access is needed because the right to read Documents, Downloads, other volumes and the like belongs to the responsible process as well: without it, the first file from there would raise a dialog of macOS. It SHALL then go on as its own responsible process, before it does anything else. In every other case it SHALL go on as it was started.

The own permissions SHALL be read by a child of the program that is its own responsible process, within two seconds and without asking macOS for anything. That child SHALL be started only when its answer counts: not for help or the version, not for a worker of another run, and not when the other process has Accessibility. When this macOS has no means for it, or the child gives no answer, the run SHALL go on as it was started, and no output SHALL be written about it.

#### Scenario: The host has no Accessibility

- **WHEN** a command runs from a process without Accessibility
- **THEN** the permissions of safari-browser itself decide

##### Example: the host has no Accessibility

- **GIVEN** a host with the right to control Safari only, and an own grant with everything
- **WHEN** `js`, `mcp` or the daemon starts
- **THEN** it starts anew as its own responsible process

##### Example: what is kept

| The host has | safari-browser itself has | Used |
| ------------ | ------------------------- | ---- |
| Accessibility | everything | the host's |
| no Accessibility | no Accessibility | the host's |
| no Accessibility | Accessibility, but the right to control Safari is refused, was never asked for, or cannot be read | the host's |
| no Accessibility | everything but Full Disk Access | the host's |
| Screen Recording, no Accessibility | everything but Screen Recording | the host's |
| neither Accessibility nor Screen Recording | everything but Screen Recording | its own |
| no Accessibility | an answer that cannot be read | the host's |

---
### Requirement: The right to control Safari is remembered

macOS tells whether a program may control Safari only while Safari runs, and the MCP server and the daemon decide once, when they start. So when safari-browser itself has the right, that SHALL be written to `~/.config/safari-browser/may-control-safari`, in a line of its own for each copy of the program: its path, and its signer with the identifier, or its code hash when it is signed ad hoc. While Safari does not run, the right SHALL count as given when the file has the line of this copy, and `setup --check` SHALL say that it was read before. That line, and no other, SHALL be removed when macOS answers that the right is not given.

#### Scenario: A server that starts before Safari

- **WHEN** the MCP server starts while Safari does not run, and safari-browser itself had the right before
- **THEN** the server uses the own grant

##### Example: what was written down

- **GIVEN** a file written by this program when it had the right
- **WHEN** the right cannot be read, for this program and for a copy at another path
- **THEN** it counts as given for the first and not for the second, and after macOS answered "refused" once it counts for neither

---
### Requirement: A run starts anew once at most

A run that goes on as its own responsible process SHALL keep its process id, its arguments, its input and its output. It SHALL NOT start anew a second time, also when macOS still names another process as responsible. The processes that it starts SHALL use the same permissions.

#### Scenario: The run goes on in the same process

- **WHEN** a run starts anew
- **THEN** who started it sees one process that ends once

##### Example: the same process goes on

- **GIVEN** a run with process id 500 whose standard input is a pipe with one line
- **WHEN** it starts anew
- **THEN** process 500 is responsible for itself and reads that line

---
### Requirement: The person can switch the own grant off

With `SAFARI_BROWSER_OWN_GRANT` set to `off`, `0`, `no` or `false`, a run SHALL go on as it was started, and `setup` SHALL ask for the process that it was started from.

#### Scenario: Switched off

- **WHEN** the variable is `off`, and the own grant would be used otherwise
- **THEN** the run goes on as it was started

---
### Requirement: setup asks for the program itself, and only with a person there

`safari-browser setup` SHALL be the only command that asks macOS for a permission. It SHALL ask for safari-browser itself: for the right to control Safari and System Events, for Accessibility, and for Screen Recording, each only when it is missing. Full Disk Access cannot be asked for: when it is missing, the output SHALL say how to add the program by hand. Without a terminal it SHALL ask for nothing and open nothing, and SHALL say so and fail unless Accessibility, Screen Recording and the right to control Safari are given. When it cannot become its own responsible process, it SHALL ask for the process that it was started from and say so. Its exit status SHALL be 0 when Accessibility, Screen Recording and the right to control Safari are given, and Full Disk Access as well when they are those of the program itself.

#### Scenario: setup without a terminal

- **WHEN** `setup` runs with its input or output not attached to a terminal, and a permission is missing
- **THEN** no dialog is raised, and the output names the command to run in a terminal

---
### Requirement: setup --check shows both states

`safari-browser setup --check` SHALL print what the process that started the run has, with its name when macOS tells it, what safari-browser itself has, and which of the two a command started in the same way uses. A right that cannot be read because the other application does not run SHALL be shown as that, and not as missing, unless it was read before. It SHALL ask macOS for nothing. Its exit status SHALL be 0 when the one that is used has Accessibility and Screen Recording.

#### Scenario: Two states

- **WHEN** the host has no Accessibility and safari-browser itself has everything
- **THEN** both are listed, and the output says that commands started this way use what safari-browser itself has

---
### Requirement: No command makes macOS ask about System Events

A native `upload`, and `open --new-window --allow-hid` with a profile, use System Events. When one runs with the own grant, also as a worker of a run that uses it, it SHALL read the right to control System Events before anything is asked of Safari. When that right is not given, or cannot be read, the command SHALL fail, and name `safari-browser setup`.

#### Scenario: System Events was never allowed

- **WHEN** one of them runs with the own grant, and that right was never asked for
- **THEN** it fails without a dialog and without a change of the page

##### Example: nothing was touched

- **GIVEN** a run that macOS would ask about System Events
- **WHEN** `upload --native` or `open --new-window --allow-hid --profile Work` runs
- **THEN** it fails before one script was sent to Safari

---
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

---
### Requirement: Permission-free fixed delay

A standalone wait with exactly one valid decimal millisecond value SHALL perform no permission attribution probe. All page and target operations SHALL retain their existing decisions.

#### Scenario: Permission-free fixed delay

- **WHEN** the invocation is a fixed local timer or a page-related wait
- **THEN** the local timer needs no permission inquiry and page-related waits retain the normal host checks.

<!-- @trace
source: idd-657-plain-wait-startup
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Utilities/OwnGrant.swift
  - Tests/SafariBrowserTests/OwnGrantTests.swift
-->
