## MODIFIED Requirements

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

### Requirement: Secrets of a script

A value that comes from `--arg-env` SHALL be a secret, and a parameter with `secret` SHALL refuse `--arg`. Every process shows its arguments to all others, so a secret SHALL NOT be in one: a step that has a secret in its arguments SHALL run in the process of `script run`, and its AppleScript SHALL reach `osascript` on the standard input. No step of a run with a secret SHALL go to the daemon, also one that has no secret in its arguments and a check: the daemon writes requests and results to its log, and a page can answer with the secret. Such a step SHALL do what its command does: code of `js` that throws or does not parse is an error, `--first-match` says on stderr when several tabs match, at each step, each AppleScript has the time that its command gives it, the words of the step mean the same in `cmd` and in `args`, `--url=x` is `--url x`, and what stands behind `--` is text whatever it begins with, and with command pacing it waits as its command does. The marker that `SAFARI_BROWSER_MARK_TAB` asks for is the one thing it does not do: a `click` with a secret marks nothing. A step with `--first-match` and no target flag of its own cannot take one, and the message SHALL say so, also when a captured value brings the secret in. A step that cannot run there (`wait` and `snapshot`, for example) SHALL be refused, by the script when it names the secret itself, before the first step when a value of the run brings it in, and at the step when a captured value contains it. The target of the run is in the arguments of `script run` already and is not looked at. In the results, in errors and in what the processes of the steps write to stderr, the value SHALL be replaced by `(secret)`, also where it is written as a string of JavaScript or of JSON, and where it lost what a step or a page takes from it: the line breaks and spaces at its ends, or its line breaks, or their kind (#493). A message that quotes a text of the page or of the script, or shows an address, SHALL replace it before the text is cut or escaped. An address SHALL still end at its first `?` or `#` when that is in the secret, so that nothing behind the secret is shown. Two things are not found: a form that a page makes itself, such as `%20` for a space, and a part of the value. The error about a JavaScript dialog has a part when the page put the value into the dialog, and `snapshot` has the first 40 characters of a longer value that is in a field, because each command cuts such a text itself. So does a step that runs as its own process with an address of more than 200 characters in a message. A page that got the value can show it, and a file that a step writes is not searched. Whoever can start `script run`, an MCP client too, can name any environment variable of its process and give its value to a page. What is written behind the name of the script without `--arg` or `--arg-env` is refused by the reader of the command line, whose message shows it.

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
