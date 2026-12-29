## MODIFIED Requirements

### Requirement: Running a script

`script run <name>` SHALL run the steps as `exec` does without a daemon that runs whole scripts: one after the other, with the target options of `exec`, `--window N` read once at the start. It SHALL print the results as `exec` does and SHALL exit with 1 when a step ended the run: an error with `onError: "abort"`, or a check that failed. `--mark-tab` and `--mark-tab-persist` SHALL be usage errors, because no marker is put around such a run (#493). With `SAFARI_BROWSER_MARK_TAB` the run goes on and SHALL say so on stderr: the process of a step inherits the variable, so a `click` step marks its tab for its own duration.

A step that runs as a process of its own, in `exec` too, SHALL be run by the program that is running, and not by what the name that started it leads to in the working directory.

What each command of `script` was asked for SHALL be all that it writes to stdout, so that it can be stored from there; everything else that it says SHALL go to stderr.

#### Scenario: Running a script

- **WHEN** a run is over
- **THEN** its exit code says whether it went to its end

##### Example: the program is started by its name

- **GIVEN** a shell that finds `safari-browser` through `PATH`, in a folder that has another program of that name
- **WHEN** `script run` and `exec` run a script with the step `wait 1`
- **THEN** the step is ok, and the other program was not started

##### Example: what is written where

| Command | stdout | stderr |
| ------- | ------ | ------ |
| `run` | the results, as JSON | notes, and what the processes of the steps write there |
| `list`, `list --json` | the lines, the JSON | nothing |
| `show` | the file | its place and its path |
| `save` | the path of the saved file | nothing |

##### Example: how a run ends

| Last result | `onError` of that step | Exit code |
| ----------- | ---------------------- | --------- |
| ok | any | 0 |
| an error, and the run went on | `continue` | 0 |
| an error | `abort` | 1 |
| `checkFailed` | `continue` | 1 |

---
### Requirement: Finding a script

`safari-browser script` SHALL find a script by its name, which is the name of a `.json` file without its ending: letters, digits, `.`, `_` and `-`, beginning with a letter or a digit. The places are a closed list, looked at in this order: `project`, the folder `.safari-browser/scripts` at the top of the repository of the working directory (the nearest folder upwards that has a `.git`; without one there is no project), and `global`, the folder `~/.config/safari-browser/scripts`. With `--dir <folder>`, which is meant for the scripts of a plugin, only that folder SHALL be used (#493). When a name is in two places, `run` SHALL say on stderr which file it uses. A link that leads nowhere is there: when the first place that has the name, or the folder of a place, is one, `run` and `show` SHALL fail and name it, and SHALL NOT use the script of another place. The same holds when it cannot be told whether a place has the name: its folder may not be read, a file is in the place of the folder, or a folder on the way to it is a link that leads nowhere. An empty `--dir`, as a variable that is not set gives it, SHALL be a usage error.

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
| neither | a folder inside of the repository | none | none, an error with the paths of both folders |
| any | any | the name `../both` | none, an error |
| project, as a link that leads nowhere, and global | a folder inside of the repository | none | none, an error that names the link |

##### Example: a place that cannot be looked into

- **GIVEN** a script with this name in the personal folder

| In the repository | `run` and `show` |
| ----------------- | ---------------- |
| no `.safari-browser`, or one without `scripts` | use the personal one |
| `.safari-browser/scripts` that may not be read, or that is a file | an error that names it |
| `.safari-browser` as a link that leads nowhere | an error that names it |
| any, with `--dir ""` | a usage error |
