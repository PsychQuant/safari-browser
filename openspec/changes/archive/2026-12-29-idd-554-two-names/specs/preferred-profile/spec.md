## MODIFIED Requirements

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
