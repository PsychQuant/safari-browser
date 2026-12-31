## ADDED Requirements

### Requirement: No script in the arguments of a process

The arguments of a process can be read by the other programs of the same person while it runs. A script can hold the address of a tab, with a token in it, the code that was given to `js`, or the path of a file. So a script that is not the same for everybody SHALL be given to `osascript` on its standard input, and SHALL NOT be in its arguments (#590). The request of `upload --native` to its worker process, which has the address of the tab, the selector and the path of the file, SHALL be given on standard input as well, and only a worker that was started by this program SHALL read it. A script with a NUL character SHALL be refused. What the script answers, its errors and its time limit SHALL be the same as before. A script may be longer than the arguments of a process can be.

Only these scripts MAY be arguments, because they hold nothing of the person: the name and the size of the front window for `screenshot`, whether System Events answers, and whether a tab is the current one of its window. This is a closed list. What was typed on the command line, and a step of `exec` or `script run` that runs as a command of its own, is in the arguments of that command, and this requirement does not change it.

#### Scenario: The list of processes while a script runs

- **WHEN** a command runs a script without the daemon
- **THEN** the arguments of `osascript` have nothing of the script

##### Example: each way to run a script

- **GIVEN** a script that asks for the arguments of the process that runs it
- **WHEN** it is run as an ordinary script, as one that lists the windows, and as one of a file dialog
- **THEN** the arguments are `/usr/bin/osascript -`, with `-s s` before the `-` for the second

##### Example: the worker of an upload

- **GIVEN** a request with the address `x?token=SECRET`
- **WHEN** the worker is started
- **THEN** its arguments are its name and the identity of the program, and it reads the request from standard input

##### Example: what comes back

- **GIVEN** a script that returns a text with blanks at its end, with accents in both forms, or of 3,000,000 characters
- **WHEN** it is run
- **THEN** the text comes back as it is, and an error of a script comes back with its text and its number
