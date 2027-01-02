## MODIFIED Requirements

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
