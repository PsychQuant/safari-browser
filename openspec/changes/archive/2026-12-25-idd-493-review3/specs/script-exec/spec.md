## MODIFIED Requirements

### Requirement: Checks of a step

A step SHALL accept `before` and `after`, each an object with `js` and `equals`, both text, and `after` also with `within`, a whole number of milliseconds from 0 to 600000, 5000 if it is left out (#493). The code SHALL run as a `js` step with the target of the step: with the target flags of the step and its `--first-match`, in whichever way they are written, and with the target of the run where the step names none. The target is looked up at each question, as each step looks it up: when the step itself makes another tab or window the one that these flags name, `after` asks there. Flags that name one tab whatever happens are `--window-id` with `--tab-in-window`, or a `--url` that only one tab matches. So does a check of a `documents` step, which has no tab itself. What the code gives SHALL be `equals`, byte for byte, apart from line breaks at the ends of both, which the value of a step does not have either; two spellings of an accented letter are two texts. `js` prints nothing also when another page came while the code ran, so when `equals` is empty, nothing SHALL be the answer twice in a row before it counts. References are values in both, as in the arguments of a step. A `before` that does not hold SHALL end the run before the step runs, with the error `checkFailed`. An `after` SHALL be asked again by the CLI, about four times a second, until it holds or its time is over, because a timer inside of the page runs slowly in a tab that nobody sees; then the run SHALL end with the error `readBackFailed`, whose message says that the step did run. A check that cannot be asked, because a name in it has no value or stands where no value can stand, holds no more than one that fails: it SHALL end the run at once, with the same two errors. All of them SHALL end the run whatever `onError` says. With command pacing each question waits as any `js` command does. Without a check a step runs as before. A script with a check SHALL NOT be sent to the daemon as a whole, because an older one does not know it.

#### Scenario: A step with a check

- **WHEN** a step that changes something has `before` and `after`
- **THEN** it runs only on the page it was written for, and the next step only after the change is there

##### Example: what runs

| `before` gives | `after` gives | Runs | Error |
| -------------- | ------------- | ---- | ----- |
| what it should | first something else, then what it should | the step and the next one | none |
| something else | not asked | nothing more | `checkFailed`, also with `onError: "continue"` |
| what it should | something else until the time is over | the step, and nothing after it | `readBackFailed` |

##### Example: the tab of the step

| Target of the run | Step | The check asks with |
| ----------------- | ---- | ------------------- |
| `--url x` | `click #save --first-match` | `--first-match --url x` |
| `--url x` | `click #save --url=y` | `--url y` |
| `--url x` | `click --window-id 7`, all in `cmd` | `--window-id 7` |
| `--url x` | `fill -- #f --url`, where `--url` is the text | `--url x` |
| `--window 2` | `documents` | the window that was second when the run began |
| `--url x` | `documents --profile Work` | `--profile Work` |

##### Example: a check that cannot be asked

| Check | `onError` of the step | Runs | Error |
| ----- | --------------------- | ---- | ----- |
| `before` with `title === 'Form $n'` | `continue` | nothing | `checkFailed` |
| `before` with `equals: "$gone"`, which has no value | `continue` | nothing | `checkFailed` |
| `after` with `equals: "$gone"` | `continue` | the step, and nothing after it | `readBackFailed` |

##### Example: what is compared

- **GIVEN** `equals` is `café` with one character for `é`
- **WHEN** the page gives `café` with an `e` and a combining accent, or with the same character
- **THEN** the first ends the run with `checkFailed`, and the second lets the step run
