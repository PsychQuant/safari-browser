## MODIFIED Requirements

### Requirement: The error of a program that ran out of time names no script

When a program that the CLI starts through its process runner (`SafariBridge.runProcessWithTimeout`, which every `osascript`, `screencapture` and `killall` of a command that has a time limit goes through) runs into its time limit, the error of the runner SHALL name the program and the number of seconds, and SHALL NOT contain what the program was given (#518): a script holds the address of a page, with its query, and hides what comes after it. A command that puts an error of its own in the place of this one, as `save-image` does, words it as its own requirement says, and SHALL NOT add what the program was given either. The worker of `mcp` and the version check of `self-update` start their programs in other ways, and are not meant here. This SHALL hold for the payload of the error as well, because an error is printed by its payload in some places, as in a daemon's wire error. The hint about Console.app SHALL follow as before.

#### Scenario: a program that runs out of time

- **WHEN** `osascript` runs into its time limit with a script that sets the address of a tab
- **THEN** the error gives the number of seconds and names `osascript`
- **AND** neither the error nor its payload contains a line of the script or the address

##### Example: a script with an address in it

- **GIVEN** a script that takes 60 seconds and has `https://a.example/reset?token=SECRET` in it, and a limit of half a second
- **WHEN** it is run
- **THEN** the error begins with `Process timed out after 1 seconds: /usr/bin/osascript`, and the next line is the hint
- **AND** it contains neither `SECRET`, `a.example` nor `delay`
