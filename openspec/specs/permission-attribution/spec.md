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
