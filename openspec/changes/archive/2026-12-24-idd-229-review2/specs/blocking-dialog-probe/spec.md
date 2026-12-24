## MODIFIED Requirements

### Requirement: setup --check says which process it checked

macOS answers a permission check for the process it holds responsible, usually the app a run was started from. Two runs of one binary can therefore get two answers, and a single answer says little without the process it was given to (#402). `safari-browser setup --check` SHALL print, besides the path of the binary and the state of each permission:

- the signature of the running code: its team and identifier, or that it is ad hoc, and its code hash;
- the processes that started it, nearest first, each with its name and process id, as far as macOS tells. When the list ends before process 1, the output SHALL say so. When process 1 itself is what started it, the output SHALL say that a starter which has ended may be missing.

It SHALL NOT print the arguments of any process. A name SHALL be printed with its control characters escaped. No private interface of macOS SHALL be used: which of the listed processes macOS holds responsible is not claimed. The exit status SHALL NOT depend on this output.

#### Scenario: setup --check says which process it checked

- **WHEN** `safari-browser setup --check` runs
- **THEN** the output has the signature and the list of processes, and raises no dialog

##### Example: a run from a terminal

- **GIVEN** process 40 `safari-browser`, started by 30 `zsh`, started by 20 `Terminal`, started by 1 `launchd`
- **WHEN** the report is made for a signed and for an ad hoc build
- **THEN** it lists the four in that order with their ids, and has the team and identifier of the first build and the code hash of both

##### Example: a process that cannot be read

- **GIVEN** a process whose parent cannot be read
- **WHEN** the report is made
- **THEN** it lists what could be read and says that macOS does not tell the rest

##### Example: a starter that has ended

- **GIVEN** a process whose parent is process 1
- **WHEN** the report is made
- **THEN** it says that launchd takes over a process whose starter has ended; for a process that another one started it does not say so
