# preferred-profile Specification

## Purpose

The Safari profile that a command without `--profile` keeps to, when the person has set one: where it is set, what counts first, and what happens when it cannot be used. A command never goes on in another profile because of a setting that is missing or broken.

## Requirements

### Requirement: Where the preferred profile is set

The system SHALL take a preferred Safari profile for a command from the first of these places that says something. The list is closed (#554):

1. the environment variable `SAFARI_BROWSER_PROFILE`. An empty variable is an answer: no preferred profile for this command, and the file is not read;
2. the key `profile` of the JSON object in `~/.config/safari-browser/config.json`. No file, or an object without the key, is no preferred profile.

The name SHALL be compared as `--profile` compares it: whole, with its case and its spaces. No name of a profile is built into the program.

The setting SHALL be read once, when the command starts, from the environment of that command. The daemon SHALL NOT use what it was started with for a request of another command: a client sends its profile with its request. The MCP server starts a command for each call, with the environment of the server, and that command reads the setting itself: a variable that is set for the server therefore counts for its calls.

#### Scenario: Where the preferred profile is set

- **WHEN** a command starts
- **THEN** the variable `SAFARI_BROWSER_PROFILE` counts before the file, and the command knows its profile before it asks Safari for anything

##### Example: the variable, the file, neither

- **WHEN** a command starts
- **THEN** the preferred profile is this:

| `SAFARI_BROWSER_PROFILE` | `config.json` | Preferred profile |
|---|---|---|
| not set | no file, or `{}` | none |
| not set | `{"profile": "個人"}` | `個人` |
| `Work` | `{"profile": "個人"}` | `Work` |
| empty | `{"profile": "個人"}` | none |

##### Example: a program that works for others

- **WHEN** the daemon is started with `SAFARI_BROWSER_PROFILE=Work`
- **THEN** a request of another command goes by the setting of that command, and `Work` is not put on it
- **AND** the MCP server itself has no preferred profile while it serves; each command that it starts reads its own

---
### Requirement: A command without --profile uses the preferred one

Every command that accepts `--profile`, and no other, SHALL act without that flag as if it had been given the preferred profile, except as "pdf-cache under a preferred profile" says. `--profile` SHALL win over the setting. The preferred profile names no tab, so it SHALL NOT count as an explicit target where one is asked for.

#### Scenario: A command without --profile uses the preferred one

- **WHEN** a command that accepts `--profile` runs without it, and a preferred profile is set
- **THEN** it acts in the windows of that profile only

##### Example: the flag, the setting, neither

- **WHEN** a command is parsed without `--profile`, with `Work` as the preferred profile
- **THEN** its profile is `Work`, and with `--profile Home` it is `Home`
- **AND** without a preferred profile it has none, as before

##### Example: the window in front is of another profile

- **WHEN** `click "#go"` runs, the window in front belongs to `Home`, and the preferred profile is `Work`
- **THEN** the click goes to the first window of `Work`, and no script names the window of `Home`

---
### Requirement: A preferred profile without a window stops the command

When no window or tab was found and the profile came from the setting, the command SHALL fail as it does with `--profile`, act in no other profile, and write one line on stderr in front of the error that names the profile, where it is set, and how to use another one or all. A command that was given `--profile` SHALL NOT get this line. `documents` answers with an empty list, as it does with `--profile`, and SHALL write the line when Safari has tabs of other profiles. For a step of a script the line is written as well, also when the step ran in the daemon, unless the step or the run was given `--profile`; the steps that ran together in one process get one line, however many of them found nothing, and a step with a process of its own has one of its own. The line is no part of the error of a step.

#### Scenario: A preferred profile without a window stops the command

- **WHEN** no window belongs to the preferred profile
- **THEN** the command fails and acts in no other profile

##### Example: no window of that profile

- **WHEN** `click "#go"` runs with the preferred profile `School`, and no window belongs to it
- **THEN** the command fails, the windows are listed and nothing else is sent to Safari
- **AND** stderr begins with a line that names `School` and `SAFARI_BROWSER_PROFILE`
- **AND** `documents --json` prints `[]` with exit code 0, and stderr has the same line

##### Example: a step

- **WHEN** a step `click "#a" --url b` finds no such tab in the windows of the preferred profile
- **THEN** stderr has the line, with the place where the profile is set, which is the path of the file when it comes from there
- **AND** it does not have it when the step has `--profile` or the script ran with `--profile Home`

---
### Requirement: A setting that cannot be used stops the command

A command that accepts `--profile` and was not given it SHALL fail with a usage error before it asks Safari for anything when the setting cannot be used, and SHALL NOT go on with all profiles. These cases are a closed list: a name that `--profile` refuses (empty in the file, blank, longer than 256 characters, or with control characters), a file that cannot be read, a link in its place or in the place of one of its two folders that leads nowhere, a file in the place of one of these folders, something there that is not a regular file of at most 64 KB, a file that is not a JSON object, a key other than `profile`, that key more than once, and a value that is not a text. The error SHALL name the variable or the path of the file. A command that was given `--profile`, and one that does not accept it, SHALL run, but for `config`, which is about the setting and fails. A command that has other ways than a tab to name what it works on (`pdf-cache get --key`) stops as well: an empty variable lets it run.

#### Scenario: A setting that cannot be used stops the command

- **WHEN** the variable or the file cannot be used
- **THEN** a command that would need it fails before it asks Safari for anything, and every other command runs

##### Example: files that cannot be used

- **WHEN** `config.json` holds `{"profil": "Work"}`, `["Work"]`, `Work`, nothing, `{"profile": 1}`, `{"profile": null}`, `{"profile": ""}`, `{"profile": "Work", "profile": "Home"}` or a name with a control character, or is a link that leads nowhere, a pipe or longer than 64 KB, or `~/.config/safari-browser` is a file or a link that leads nowhere
- **THEN** `click "#go"` fails with a usage error that names the file, and Safari is asked nothing
- **AND** with an empty `SAFARI_BROWSER_PROFILE` it runs

##### Example: a command that names a profile runs

- **WHEN** the setting cannot be used
- **THEN** `click "#go" --profile Home` and `history` run

---
### Requirement: A script keeps to one profile

When a preferred profile is set, each step of `exec` and `script run` that names a target flag of its own but no `--profile` SHALL use the profile of the run: the one of the run's `--profile`, else the preferred one. It holds on both paths, step by step and in the daemon, and also when the setting cannot be used and the run was given `--profile`. Without a preferred profile such a step looks in every profile, as before.

Step by step, the profile SHALL NOT become a word of the step: it is handed to the process of the step in its environment, with the place that it comes from (`SAFARI_BROWSER_PROFILE_ORIGIN`, which counts only when the parent process wrote it), and "none" is handed on too, so that a file that changes while the script runs changes nothing. In the daemon, which knows no setting, it is the step's `--profile`; a script does not go to the daemon when the name begins with `-` or has a `$` in it, because as a word it would be read as something else, nor when it has a `documents` step and the profile is the preferred one, because the empty list that the daemon gives does not say that tabs of other profiles were left out.

#### Scenario: A script keeps to one profile

- **WHEN** a script runs under a preferred profile
- **THEN** every step acts in the windows of one profile, unless it has a `--profile` of its own

##### Example: the process of a step

| Preferred profile | Run | Handed to every step |
|---|---|---|
| none | `exec` | none |
| none | `exec --profile Home` | none; a step without a target flag gets `--profile Home` with the other target flags of the run |
| `Work` | `exec` | `Work` |
| `Work`, or a setting that cannot be used | `exec --profile Home` | `Home` |
| `-W $flag` | `exec` | `-W $flag`, also when a value of the script is called `flag` |

- **AND** the words of each step are those of the script, also when its target flag is in `cmd` in front of a `--`, or comes with a value

##### Example: in the daemon

- **WHEN** a script goes to the daemon with the preferred profile `Work`
- **THEN** a step `click "#a" --url b` is sent with `--profile Work`, and with `exec --profile Home` it is sent with `--profile Home`
- **AND** a step that has `--profile` is sent as it is, and so is a step without a target flag, which gets the target flags of the run

---
### Requirement: open --new-window under a preferred profile

`open --new-window` SHALL refuse a preferred profile as it refuses `--profile` (#383), with the same two flags to go on, because Safari picks the profile of a new window. The error SHALL say where the profile is set.

#### Scenario: open --new-window under a preferred profile

- **WHEN** a new window is asked for under a preferred profile
- **THEN** nothing is opened, and the error says where the profile is set

##### Example: the setting is named

- **WHEN** `open <url> --new-window` runs with the preferred profile `Work` from the variable
- **THEN** the command fails, opens nothing and says that the profile comes from `SAFARI_BROWSER_PROFILE`
- **AND** with `--profile Home` the error says nothing of a setting

---
### Requirement: pdf-cache under a preferred profile

`pdf-cache get` reads the cache of the default profile and of no other. Under a preferred profile it SHALL refuse a tab as the selection, as it refuses `--profile`: the page is one of that profile, and the copy that the default profile has of its address can be another person's. The error SHALL say where the profile is set, name `save-pdf`, and say that an empty variable lets a tab be named. A row of the list (`--key`, `--file`) was picked by a person, and SHALL be copied as before.

#### Scenario: pdf-cache under a preferred profile

- **WHEN** `pdf-cache get` runs under a preferred profile
- **THEN** a tab is refused as the selection before Safari is asked for anything, and a row of the list is not

##### Example: a tab, and a row of the list

- **WHEN** the preferred profile is `Work`
- **THEN** `pdf-cache get a.pdf` with `--url x`, `--window 1` or `--window-id 5822` is a usage error that names `SAFARI_BROWSER_PROFILE` and `save-pdf`
- **AND** with `--key 9F3A62C1`, or with `--source webkit-pdfs --file a.pdf`, it runs
- **AND** without a preferred profile `--url x` is accepted, and `--url x --profile Work` is refused as before

---
### Requirement: config shows what is set

`safari-browser config` SHALL print the preferred profile and where it is set, or that there is none and the path of the file that could set one. With `--json` it SHALL print one object with `profile`, `source` (`environment` or `file`) and `file`, the first two `null` when there is no preferred profile. When the setting cannot be used it SHALL fail with the error that the other commands give. It SHALL ask Safari for nothing and write nothing.

#### Scenario: config shows what is set

- **WHEN** `config` runs
- **THEN** it says which profile counts and where it is set

##### Example: text and JSON

- **WHEN** `config` runs with `Work` in the variable, with `個人` in the file, and without a setting
- **THEN** it prints `profile: Work (from SAFARI_BROWSER_PROFILE)`, `profile: 個人 (from <path>)`, and a line that says none and that commands look at the windows of every profile
- **AND** with `--json` and no setting it prints `{"file":"<path>","profile":null,"source":null}`
