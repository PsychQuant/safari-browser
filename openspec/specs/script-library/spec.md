# script-library Specification

## Purpose

Scripts with a name: where they are kept, how one is saved, listed, shown and run, what its parameters are, and what happens to a secret. The steps themselves are those of `exec` (`script-exec`).

## Requirements

### Requirement: Finding a script

`safari-browser script` SHALL find a script by its name, which is the name of a `.json` file without its ending: letters, digits, `.`, `_` and `-`, beginning with a letter or a digit. The places are a closed list, looked at in this order: `project`, the folder `.safari-browser/scripts` at the top of the repository of the working directory (the nearest folder upwards that has a `.git`; without one there is no project), and `global`, the folder `~/.config/safari-browser/scripts`. With `--dir <folder>`, which is meant for the scripts of a plugin, only that folder SHALL be used (#493). When a name is in two places, `run` SHALL say on stderr which file it uses.

#### Scenario: where a script comes from

- **WHEN** a name is given to `run` or `show`
- **THEN** the first place that has it is used, and a name that no place has is an error that names the places

##### Example: where a name is looked for

| Place of the script | Working directory | Options | Used |
| ------------------- | ----------------- | ------- | ---- |
| project and global | a folder inside of the repository | none | project, with a note |
| global | a folder inside of the repository | none | global |
| project and global | a folder outside of any repository | none | global |
| global | any | `--dir` of another folder | none, an error |
| any | any | the name `../both` | none, an error |

---
### Requirement: Saving, listing and showing scripts

`script save <name> --script <file> --to project|global` SHALL check that the file is a script that can run before it saves its bytes as they are. It SHALL refuse a name that is taken, unless `--force` is given, and a failure SHALL leave the script that was there. `script list` SHALL print one line for each script with its name, its place, its description and its parameters, those that can be left out in brackets; `--json` adds the path and the rules of each parameter. A script that cannot be read SHALL be in the list with the reason. `script show <name>` SHALL print the file. None of the three SHALL send anything to Safari (#493).

#### Scenario: Saving a script

- **WHEN** a script is saved
- **THEN** the file is complete or not there

##### Example: what is saved

| File | Name | `--force` | Result |
| ---- | ---- | --------- | ------ |
| a script | free | no | saved, byte for byte |
| a script | taken | no | an error that names `--force`; the old script stays |
| a script | taken | yes | replaced |
| `{}` | taken | yes | an error; the old script stays |

#### Scenario: Listing scripts

- **WHEN** the project and the personal folder have scripts
- **THEN** those of the project come first

##### Example: a script of each place

- **GIVEN** `form` in the project, with a description, the parameter `id` and the parameter `note` that can be left out, and `plain` and a broken file in the personal folder
- **WHEN** `script list` runs
- **THEN** the lines are `form` with `project`, the description and `id, [note]`, then the broken one with its reason, then `plain` with `global`

---
### Requirement: Parameters of a script

A script SHALL be the JSON array of steps that `exec` takes, or an object with `steps` and, if wanted, `description` and `params`; no other key is accepted. A parameter SHALL have a name of letters, digits and `_` that does not begin with a digit, and can have `description`, `required` (true unless it says otherwise), `pattern`, a regular expression that the whole value has to match, and `secret`. `script run` SHALL take values as `--arg name=value` and `--arg-env name=VARIABLE`. Before the first request to Safari it SHALL refuse a required parameter that is missing or empty, a value that does not match, a name that the script does not have, and one that is given twice. No such message SHALL contain a value (#493).

In a step, `$name` SHALL be the value of the parameter as a captured value is one (see script-exec, "Variable capture and substitution"): a string in code, the text itself in any other argument. A parameter that can be left out and is left out SHALL be the empty text. The script itself SHALL be refused when a step uses a name that is neither a parameter nor captured by an earlier step, when a step captures into the name of a parameter, and when `${raw:name}` would make code of a parameter.

#### Scenario: Parameters

- **WHEN** a script with parameters is run
- **THEN** they are all checked before its first step

##### Example: what stops a run before the page is touched

| `params` of the script | Given | Result |
| ---------------------- | ----- | ------ |
| `id` with the pattern `[0-9]{6}`, `note` not required | `id=123456` | runs, `$note` is empty |
| the same | nothing | error, `id` is missing |
| the same | `id=1234567` | error, does not match |
| the same | `id=123456` and `other=1` | error, no parameter `other` |
| the same | `--arg-env id=UNSET` | error, no variable `UNSET` |

##### Example: a script that is refused

| Script | Because of |
| ------ | ---------- |
| a parameter `a` and a step with `${raw:a}` | code made of a parameter |
| a step with `$b`, which nothing gives a value to | an unknown name |
| a parameter `a` and a step that captures into `a` | the name is taken |

##### Example: a value with quotes and dollars

- **GIVEN** a parameter `v`, a `js` step with `$v` and a `fill` step with `$v`
- **WHEN** the value has quotes, a backslash, `$v`, `${raw:v}` or a line break
- **THEN** the code has it as a string that reads as the value, and `fill` gets the value

---
### Requirement: Secrets of a script

A value that comes from `--arg-env` SHALL be a secret, and a parameter with `secret` SHALL refuse `--arg`. Every process shows its arguments to all others, so a secret SHALL NOT be in one: a step that has a secret in its arguments SHALL run in the process of `script run`, its AppleScript SHALL reach `osascript` on the standard input, and the daemon SHALL NOT get it, because it writes requests to its log. A step that cannot run there (`wait` and `snapshot`, for example) SHALL be refused, by the script when it names the secret itself, and at the step when a captured value contains it. In the results, in errors and in what the processes of the steps write to stderr, the value SHALL be replaced by `(secret)`, also where it is written as a string of JavaScript (#493). A page that got the value can show it, and a file that a step writes is not searched.

#### Scenario: Secrets

- **WHEN** a step fills a field with a secret
- **THEN** no process has the value in its arguments and no line of the output has it

##### Example: where the value goes

| Step | Runs | In the output |
| ---- | ---- | ------------- |
| `fill #u $user`, no secret | as its own process | as it is |
| `fill #p $pw` | in the process of `script run` | `(secret)` |
| `get url`, whose answer contains the value | as its own process | `(secret)` |
| `wait --js $pw` | not at all, the script is refused | the message names `wait` |

##### Example: the command line of osascript

- **WHEN** a script with a secret runs in AppleScript, also one that ends in a timeout
- **THEN** the arguments of `osascript` and the message have nothing of it

---
### Requirement: Running a script

`script run <name>` SHALL run the steps as `exec` does without a daemon that runs whole scripts: one after the other, with the target options of `exec`, `--window N` read once at the start. It SHALL print the results as `exec` does and SHALL exit with 1 when a step ended the run: an error with `onError: "abort"`, or a check that failed. `--mark-tab` and `--mark-tab-persist` SHALL be usage errors, because no marker is put around such a run (#493).

#### Scenario: Running a script

- **WHEN** a run is over
- **THEN** its exit code says whether it went to its end

##### Example: how a run ends

| Last result | `onError` of that step | Exit code |
| ----------- | ---------------------- | --------- |
| ok | any | 0 |
| an error, and the run went on | `continue` | 0 |
| an error | `abort` | 1 |
| `checkFailed` | `continue` | 1 |
