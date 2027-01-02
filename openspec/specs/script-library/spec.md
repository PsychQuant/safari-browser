# script-library Specification

## Purpose

Scripts with a name: where they are kept, how one is saved, listed, shown and run, what its parameters are, and what happens to a secret. The steps themselves are those of `exec` (`script-exec`).

## Requirements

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

---
### Requirement: Saving, listing and showing scripts

`script save <name> --script <file> --to project|global` SHALL check that the file is a script that can run before it saves its bytes as they are: that it can be read, that each step is a command that a script can use, down to its subcommand, and what "Parameters of a script" asks of names. Whether a selector finds something is not known then. It SHALL refuse a name that is taken, unless `--force` is given, and a failure SHALL leave the script that was there, and nothing else. It SHALL print the path of the saved file. `script list` SHALL print one line for each script with its name, its place, its description and its parameters, those that can be left out in brackets; `--json` adds the path and the rules of each parameter. A script that cannot be read SHALL be in the list with the reason. A folder can be a symbolic link. One that is not there has no scripts, and one that is there and cannot be read SHALL be an error, not an empty list. `script show <name>` SHALL print the file on stdout, and the place and the path of the file on stderr. `save` and `list` count the steps of a script against the usual limit of 1000; one with more SHALL NOT be saved and is in the list with that reason, though `run --max-steps` can run it. None of the three SHALL send anything to Safari (#493).

#### Scenario: Saving a script

- **WHEN** a script is saved
- **THEN** the file is complete or not there

##### Example: what is saved

| File | Name | `--force` | Result |
| ---- | ---- | --------- | ------ |
| a script | free | no | saved, byte for byte; its path is printed |
| a script | taken | no | an error that names `--force`; the old script stays |
| a script | taken | yes | replaced |
| `{}` | taken | yes | an error; the old script stays |
| a step `clik`, `screenshot` or `storage local fetch k`, or an `if` that is none | taken | yes | an error; the old script stays, and no other file is left |

#### Scenario: Showing a script

- **WHEN** `script show form` runs, and the project has `form`
- **THEN** stdout has the file, and stderr one line with `project` and the path
- **AND** stdout has the bytes of the file as they are, also of one in UTF-16 (#570)

#### Scenario: Listing scripts

- **WHEN** the project and the personal folder have scripts
- **THEN** those of the project come first

##### Example: a script of each place

- **GIVEN** `form` in the project, with a description, the parameter `id` and the parameter `note` that can be left out, and `plain` and a broken file in the personal folder
- **WHEN** `script list` runs
- **THEN** the lines are `form` with `project`, the description and `id, [note]`, then the broken one with its reason, then `plain` with `global`

##### Example: a folder that is a link, is not there or cannot be read

| Folder | `script list` |
| ------ | ------------- |
| a link to a folder with `form.json` | `form` |
| not there | no line of it |
| a link that leads nowhere, or a folder inside of such a link | an error |
| a file in its place | an error that names it |

---
### Requirement: Parameters of a script

A script SHALL be the JSON array of steps that `exec` takes, or an object with `steps` and, if wanted, `description` and `params`; no other key is accepted. A parameter SHALL have a name of letters, digits and `_` that does not begin with a digit, and can have `description`, `required` (true unless it says otherwise), `pattern`, a regular expression that the whole value has to match, and `secret`. A pattern that cannot be used for a whole value, because it ends in a comment without a line break, SHALL be refused with the script. `script run` SHALL take values as `--arg name=value` and `--arg-env name=VARIABLE`. Before the first request to Safari it SHALL refuse a required parameter that is missing or empty, a value that does not match, a name that the script does not have, and one that is given twice. An empty value is none: a parameter that can be left out is then left out, whatever its pattern is. It SHALL also refuse there what only the values show, for a step whose `if` does not rule it out: a value that begins with `-` where the command of the step would read it as an option (script-exec, "Variable capture and substitution"), also when a captured value stands behind it, unless it is one `-` alone and what follows decides, and a secret in a step, or in a check of one, that cannot take it, also when a captured value stands beside the secret. No such message SHALL contain a value, nor what was given in the place of a name, because a shell can have put a password there; it says which of the arguments it is, and which names there are (#493).

In a step, `$name` SHALL be the value of the parameter as a captured value is one (see script-exec, "Variable capture and substitution"): a string in code, the text itself in any other argument. A parameter that can be left out and is left out SHALL be the empty text. The script itself SHALL be refused when a step uses a name, also in `if`, that is neither a parameter nor captured by an earlier step, when a step captures into the name of a parameter, and when a step has `${raw:name}` for a parameter, wherever it stands. No value is put into `cmd`, so a script with a reference there, `$name` or `${raw:name}`, SHALL be refused as well. In code, that of a step or of a check, a `$name` that stands where no value can stand (script-exec, "Variable capture and substitution") SHALL be refused too, for a parameter and for a captured value: that does not depend on the value. `exec` finds it when the step runs. Code with `${raw:name}` is looked at when its step runs, because what is put in is part of the code.

#### Scenario: Parameters

- **WHEN** a script with parameters is run
- **THEN** they are all checked before its first step

##### Example: what stops a run before the page is touched

| `params` of the script | Given | Result |
| ---------------------- | ----- | ------ |
| `id` with the pattern `[0-9]{6}`, `note` not required | `id=123456` | runs, `$note` is empty |
| the same | nothing | error, `id` is missing |
| the same | `id=1234567` | error, does not match |
| the same | `id=123456` and `other=1` | error, the second `--arg` is for no parameter; the names are `id` and `note` |
| the same | `--arg-env id=UNSET` | error, there is no such variable for `id` |
| `n` with the pattern `[0-9]+`, not required | `n=` | runs, `$n` is empty |

##### Example: what only the values show

- **GIVEN** a script with a step `click #go` and one of these after it

| Second step | Given | Result |
| ----------- | ----- | ------ |
| `fill #f $v` | `v=-100` | error that says to put `--` in front; nothing is clicked |
| `fill #f $v$u`, `u` captured before | `v=-x` | the same |
| `fill #f $v$u`, `u` captured before | `v=-` | known at the step only: runs when `$u` is empty, or else the step fails |
| `fill -- #f $v` | `v=-100` | runs, and the field gets `-100` |
| `wait --js $v`, `v` not declared as a secret | `--arg-env v=TOKEN` | error, `wait` cannot take a secret; nothing is clicked |
| `wait --js "$v === $u"`, `u` captured before | `--arg-env v=TOKEN` | the same |
| `click #save --first-match` with an `after` whose code has `$v` | `--arg-env v=TOKEN` and `--url x` | error, a check cannot take a secret with this target; nothing is clicked |

##### Example: a script that is refused

| Script | Because of |
| ------ | ---------- |
| a parameter `a` and a step with `${raw:a}` in `args`, in a check or in `if` | code made of a parameter |
| a step with `$b`, which nothing gives a value to | an unknown name |
| a parameter `mode` and a step with `if: "$mdoe exists"` | an unknown name |
| a step `clik` | no command |
| a step whose `cmd` is `fill #f $id`, `get $what` or `fill #f ${raw:v}` | a value belongs into `args` |
| a `js` step `'T: $n'`, or a check `title === 'Form $n'` | `$n` is inside a string |
| a `wait` step with `return document.title === $n` | the condition is no expression |
| a parameter `a` and a step that captures into `a` | the name is taken |
| a step that captures `u` and has `$u` in its `before`, also when its `after` is the same | an unknown name: it is there for `after` only |
| the pattern `(?x) [0-9]+ # the id` | a comment at its end |

##### Example: a value with quotes and dollars

- **GIVEN** a parameter `v`, a `js` step with `$v` and a `fill` step with `$v`
- **WHEN** the value has quotes, a backslash, `$v`, `${raw:v}` or a line break
- **THEN** the code has it as a string that reads as the value, and `fill` gets the value

---
### Requirement: Secrets of a script

A value that comes from `--arg-env` SHALL be a secret, and a parameter with `secret` SHALL refuse `--arg`. Every process shows its arguments to all others, so a secret SHALL NOT be in one: a step that has a secret in its arguments SHALL run in the process of `script run`, and its AppleScript SHALL reach `osascript` on the standard input. No step of a run with a secret SHALL go to the daemon, also one that has no secret in its arguments and a check: the daemon writes requests and results to its log, and a page can answer with the secret. Such a step SHALL do what its command does: code of `js` that throws or does not parse is an error, `--first-match` says on stderr when several tabs match, at each step, each AppleScript has the time that its command gives it, the words of the step mean the same in `cmd` and in `args`, `--url=x` is `--url x`, and what stands behind `--` is text whatever it begins with, and with command pacing it waits as its command does. The marker that `SAFARI_BROWSER_MARK_TAB` asks for is the one thing it does not do: a `click` with a secret marks nothing. A step with `--first-match` and no target flag of its own cannot take one, and the message SHALL say so, also when a captured value brings the secret in. A step that cannot run there (`wait` and `snapshot`, for example) SHALL be refused, by the script when it names the secret itself, before the first step when a value of the run brings it in, and at the step when a captured value contains it, also where a captured listing shows it with escapes in the place of its control characters. The target of the run is in the arguments of `script run` already and is not looked at. In the results, in errors and in what the processes of the steps write to stderr, the value SHALL be replaced by `(secret)`, also where it is written as a string of JavaScript or of JSON, and where it lost what a step or a page takes from it: the line breaks and spaces at its ends, or its line breaks, or their kind (#493). It SHALL be found as well where an error shows a text of a page or of a dialog with escapes in the place of its control characters (#581); and where `snapshot` lists the text of an element, in which each run of whitespace, a tab or a no-break space included, is one space (#669); a text of a result that reads the same as such a form is replaced too. Where two such places overlap, all of both SHALL be replaced. A message that quotes a text of the page or of the script, or shows an address, SHALL replace it before the text is cut, where the step runs in the process of `script run`; what a process of its own writes is looked through after that, in the forms above. An address SHALL still end at its first `?` or `#` when that is in the secret, so that nothing behind the secret is shown. Two things are not found: a form that a page makes itself, such as `%20` for a space, and a part of the value. The error about a JavaScript dialog has a part when the page put the value into the dialog, and `snapshot` has the first 40 characters of a longer value that is in a field, because each command cuts such a text itself. So does a step that runs as its own process with an address of more than 200 characters in a message, or with one that has the first `?` or `#` in the value. A page that got the value can show it, and a file that a step writes is not searched. Whoever can start `script run`, an MCP client too, can name any environment variable of its process and give its value to a page. What is written behind the name of the script without `--arg` or `--arg-env` is refused by the reader of the command line, whose message shows it.

#### Scenario: Secrets

- **WHEN** a step fills a field with a secret
- **THEN** no process has the value in its arguments and no line of the output has it

##### Example: where the value goes

| Step | Runs | In the output |
| ---- | ---- | ------------- |
| `fill #u $user`, no secret | as its own process | as it is |
| `fill #p $pw` | in the process of `script run` | nothing, as `fill` prints nothing |
| `js` with the code `$pw` | in the process of `script run` | `(secret)` |
| `get url`, whose answer contains the value | as its own process, which does not use the daemon | `(secret)` |
| `js`, whose answer is JSON that contains the value | as its own process, which does not use the daemon | `(secret)` in the JSON |
| `wait --js $pw` | not at all, the script is refused | the message names `wait` |

##### Example: the command line of osascript

- **WHEN** a script with a secret runs in AppleScript, also one that ends in a timeout
- **THEN** the arguments of `osascript` and the message have nothing of it

##### Example: a check that quotes a secret

- **GIVEN** a secret with a quote, a slash and a line break, or one of 320 characters
- **WHEN** a check expects it and the page gives something else, or the page gives it and the check expects something else
- **THEN** the error has `(secret)` in its place, and no part of the value

##### Example: a long value in the address of a page

- **GIVEN** a secret of 300 characters, and a `js` step that has it and goes to `/verify/` with it
- **WHEN** the note about the navigation shows the address, which is cut at 200 characters
- **THEN** it ends in `/verify/(secret)`, and no part of the value is there

##### Example: an address that ends inside of a secret

| Secret | Address | Shown |
| ------ | ------- | ----- |
| `pa#ss` | `https://a.example/u/pa#ss&token=XYZ` | `https://a.example/u/(secret)#…` |
| `a?b#c` | `https://a.example/u/a?b#c/XYZ` | `https://a.example/u/(secret)?…` |
| `pass` | `https://a.example/u/pass?token=XYZ` | `https://a.example/u/(secret)?…` |
| `XYZ` | `https://a.example/u/a#XYZ` | `https://a.example/u/a#…` |

##### Example: a secret with line breaks

| Value of the variable | A step answers | In the output |
| --------------------- | -------------- | ------------- |
| `hunter2` and a line feed, a carriage return or both | `hunter2` | `(secret)` |
| `hun`, both line breaks, `ter2` | the text with one line feed, as a text area has it, or none, as an input has it | `(secret)` |
| `hun`, two spaces or a line feed, `ter2` | the text on one line with one space, as the text of a dialog has it | `(secret)` |

##### Example: a secret with a control character in an error

- **GIVEN** a secret with ESC, a tab, a line feed, U+009B, U+202E or U+2028 in it, and a quote or a backslash
- **WHEN** an error shows it, its JSON or its shell word with escapes in the place of the control characters, as it shows what a page threw, or as it shows the text of a dialog
- **THEN** the output has `(secret)` in its place

##### Example: a secret that a listing folds

- **GIVEN** a secret `alpha`, a tab, `beta`, and a page that has it in a heading, a link or a button
- **WHEN** a script has a step `snapshot` that lists it (a heading needs `--page`), with or without `--json`
- **THEN** the output has `(secret)` in the place of `alpha beta`
- **AND** the same holds when an input took a line break out of the secret before, and when the element shows the JSON of it
- **AND** a step of the script with `alpha beta` in its own words is not one with the secret

##### Example: forms that overlap

| Secrets | Text | In the output |
| ------- | ---- | ------------- |
| `abab` | `xababab` | `x(secret)` |
| `ab` | `abab` | `(secret)(secret)` |
| `x` with ESC and `p`, and `p4ssw0d` | `x\u{1B}p4ssw0d` | `(secret)` |

##### Example: JSON inside of JSON

- **GIVEN** a secret with a quote, a slash, a backslash, a line feed or a tab
- **WHEN** a page answers with the JSON of it, or with the JSON of a text that has that JSON in it, with `/` as it is or as `\/`
- **THEN** the output has `(secret)` in its place both times

##### Example: a value that a step has in its own words

- **GIVEN** a script with the secret parameter `pw`, whose value is `1000`, and a step `wait 1000`
- **WHEN** the script runs
- **THEN** the step is refused, because its process would show the value, and the error says that the words of the step contain the value of `pw`, without the value
- **AND** when the parameter is called `pin1000`, or the step is `wait 1000` in `cmd` alone, the error has `(secret)` in the place of the value

##### Example: a step with a secret does what the command does

| Step | Result |
| ---- | ------ |
| `js` with `missing.value = $pw` on a page without `missing` | an error, and the next step does not run |
| `fill` or `js` with `--url` and `--first-match`, two tabs match | the first tab, and one line on stderr |
| two such steps | one line for each |
| `fill --url=y #p $pw`, `fill --url y` in `cmd`, or `storage local` in `cmd` and `set k $pw` in `args` | runs, in the tab `y` where it is named, also when it is not the first tab of its window |
| `fill -- #p $pw`, also with `--` in `cmd`, for the password `-7up` | the field gets it |


<!-- @trace
source: idd-669-folded-secret
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/NamedScriptTests.swift
  - Sources/SafariBrowser/Scripts/ScriptSecrets.swift
  - CHANGELOG.md
-->

---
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
