## MODIFIED Requirements

### Requirement: Secrets of a script

A value that comes from `--arg-env` SHALL be a secret, and a parameter with `secret` SHALL refuse `--arg`. Every process shows its arguments to all others, so a secret SHALL NOT be in one: a step that has a secret in its arguments SHALL run in the process of `script run`, its AppleScript SHALL reach `osascript` on the standard input, and the daemon SHALL NOT get it, because it writes requests to its log. Such a step SHALL do what its command does: code of `js` that throws or does not parse is an error, `--first-match` says on stderr when several tabs match, at each step, each AppleScript has the time that its command gives it, the words of the step mean the same in `cmd` and in `args`, `--url=x` is `--url x`, and what stands behind `--` is text whatever it begins with, and with command pacing it waits as its command does. The marker that `SAFARI_BROWSER_MARK_TAB` asks for is the one thing it does not do: a `click` with a secret marks nothing. A step with `--first-match` and no target flag of its own cannot take one, and the message SHALL say so, also when a captured value brings the secret in. A step that cannot run there (`wait` and `snapshot`, for example) SHALL be refused, by the script when it names the secret itself, before the first step when a value of the run brings it in, and at the step when a captured value contains it. The target of the run is in the arguments of `script run` already and is not looked at. In the results, in errors and in what the processes of the steps write to stderr, the value SHALL be replaced by `(secret)`, also where it is written as a string of JavaScript or of JSON, and where it lost what a step or a page takes from it: the line breaks and spaces at its ends, or its line breaks, or their kind (#493). A message that quotes a text of the page or of the script, or shows an address, SHALL replace it before the text is cut or escaped. Two things are not found: a form that a page makes itself, such as `%20` for a space, and a part of the value. The error about a JavaScript dialog has a part when the page put the value into the dialog, and `snapshot` has the first 40 characters of a longer value that is in a field, because each command cuts such a text itself. So does a step that runs as its own process with an address of more than 200 characters in a message. A page that got the value can show it, and a file that a step writes is not searched. Whoever can start `script run`, an MCP client too, can name any environment variable of its process and give its value to a page. What is written behind the name of the script without `--arg` or `--arg-env` is refused by the reader of the command line, whose message shows it.

#### Scenario: Secrets

- **WHEN** a step fills a field with a secret
- **THEN** no process has the value in its arguments and no line of the output has it

##### Example: where the value goes

| Step | Runs | In the output |
| ---- | ---- | ------------- |
| `fill #u $user`, no secret | as its own process | as it is |
| `fill #p $pw` | in the process of `script run` | nothing, as `fill` prints nothing |
| `js` with the code `$pw` | in the process of `script run` | `(secret)` |
| `get url`, whose answer contains the value | as its own process | `(secret)` |
| `js`, whose answer is JSON that contains the value | as its own process | `(secret)` in the JSON |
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

##### Example: a secret with line breaks

| Value of the variable | A step answers | In the output |
| --------------------- | -------------- | ------------- |
| `hunter2` and a line feed, a carriage return or both | `hunter2` | `(secret)` |
| `hun`, both line breaks, `ter2` | the text with one line feed, as a text area has it, or none, as an input has it | `(secret)` |

##### Example: a step with a secret does what the command does

| Step | Result |
| ---- | ------ |
| `js` with `missing.value = $pw` on a page without `missing` | an error, and the next step does not run |
| `fill` or `js` with `--url` and `--first-match`, two tabs match | the first tab, and one line on stderr |
| two such steps | one line for each |
| `fill --url=y #p $pw`, `fill --url y` in `cmd`, or `storage local` in `cmd` and `set k $pw` in `args` | runs, in the tab `y` where it is named, also when it is not the first tab of its window |
| `fill -- #p $pw`, also with `--` in `cmd`, for the password `-7up` | the field gets it |

---
### Requirement: Running a script

`script run <name>` SHALL run the steps as `exec` does without a daemon that runs whole scripts: one after the other, with the target options of `exec`, `--window N` read once at the start. It SHALL print the results as `exec` does and SHALL exit with 1 when a step ended the run: an error with `onError: "abort"`, or a check that failed. `--mark-tab` and `--mark-tab-persist` SHALL be usage errors, because no marker is put around such a run (#493). With `SAFARI_BROWSER_MARK_TAB` the run goes on and SHALL say so on stderr: the process of a step inherits the variable, so a `click` step marks its tab for its own duration.

What each command of `script` was asked for SHALL be all that it writes to stdout, so that it can be stored from there; everything else that it says SHALL go to stderr.

#### Scenario: Running a script

- **WHEN** a run is over
- **THEN** its exit code says whether it went to its end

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
