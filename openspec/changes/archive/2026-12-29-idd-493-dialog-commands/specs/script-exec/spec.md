## MODIFIED Requirements

### Requirement: A dialog of a step

A step SHALL accept `dialog`, an object with `from`, `message` and `button`, all text, and `within`, a whole number of milliseconds from 1 to 600000, 10000 if it is left out: a dialog is in time when a look sees it that began by then, and the look for the press as well; the time starts when the command is started, and what it needs to come up counts (#493). A `message` or a `button` without a character that can be seen SHALL be refused, because Accessibility does not tell an empty text from a missing one. It is for the commands `click`, `fill`, `js`, `press` and `type`, and SHALL be refused for every other one. `from` is the address in the heading of the dialog: scheme, host and, if it has one, port, with nothing behind it. `message` is the whole text that the page gives the dialog. `button` is the title of a button.

The program SHALL look for the dialog while the command of the step runs, because a page stands still until its dialog is answered, and only in the window of the step. The tab is looked up once, before the step, with the target of the step or, where it names none, that of the run, and the command gets this very tab, by its window id and its position, so that both are about the same one. The command goes to Safari itself and not through the daemon, which runs one script after the other and would stand still until the dialog is answered. When the run ends before its command does, the program SHALL end the process of the command, so that it does not go on with the page, and an error that no dialog came says so: what the command did by then is not known. A target that is an address stays an address, because another page can stand at that position by then; the command looks for it again and fails when it is gone. A target of the step stays among its words, where a secret in it is treated as in any other word. It SHALL press the button when all of these hold, and only then:

1. the dialog has two texts, the heading that Safari writes and what the page says;
2. the heading has one address, and it is `from`. The address is taken out of the heading without a look at `from`. Behind a quotation mark or an opening bracket it goes to the mark that closes it, which there has to be once. Else it stands behind nothing, white space, a colon, also a full-width one, or a letter that is not ASCII, and goes to the next white space or full-width colon, without a colon at its end. Behind it, up to the next white space, where a space without a width is none, nothing in ASCII may follow but a colon, a quotation mark, `)` or `>`: else it is not known where it ends, and the heading does not count;
3. what the page says is `message`, byte for byte, apart from line breaks at the ends;
4. one button, and not two, has the title `button`, apart from white space at the ends and from the ways in which Unicode writes one letter;
5. there is no field to write in, as a `prompt` has.

When the look before the step has found no dialog, and again just before the press, Safari SHALL be asked which tab the window shows. When it is another one by its place, the run ends, the first time before the command runs; without an answer the program looks again, until the time is over. Then the dialog SHALL be read again, has to be the first right one that was seen, with the same texts and buttons, and is judged by the same five points; when that one is gone or another one is there, the run ends. The press uses Accessibility, so it needs that permission, moves no pointer and brings nothing to the front. No button is ever pressed that the script does not name, and no second dialog is answered. A dialog that has two texts and buttons and is another one ends the run at once, also when the right one would follow; one that has less can be on its way up, or on its way out, and is looked at again as long as it has nothing that the first look at it did not have, or only more; once it is gone, no later one is answered. This goes on until the time is over.

The program cannot know which code of the page opened a dialog. One that a timer of the same page puts up after the look before the step is answered as well when it is the same in all points, and so is one that takes the place of the first between two looks and has the same texts and buttons, one of a tab that comes to the front in the moment between the question to Safari and the press, or one of another page of the same address that takes the place of the tab in its window, or that stands in this window when the command finds the page of `--url` in another one, in the moment after the lookup. A target that is no address means the page that stands at this place when the command gets there, as it does without a `dialog`.

Whatever keeps the dialog from being answered SHALL end the run, whatever `onError` says: the next steps count on the answer. The error is `dialogNotPressed` when no button was pressed, and `dialogNotOver` when one was, or may have been, and it is not known that all is over. When the step itself fails before a press and a whole look after that sees no dialog, its error is recorded, and `onError` and `after` count as without a `dialog`; with a dialog open, or when the window does not show the tab of the step any more, the error is `dialogNotPressed`, and `dialogNotOver` after a press. A dialog that is on its way out may lack its texts, but not one of several buttons: that can be another one. The step is over when its command has ended and a whole look after that sees no dialog. Only then `after` is asked. The look sees the tab that the window shows: when a command that succeeded brought another tab to the front, as a link that opens one does, a dialog in the tab of the step is not seen.

References are values in the three texts, as in the arguments of a step. An error SHALL quote what the dialog says, without the secrets of the run.

#### Scenario: A dialog of a step

- **WHEN** a step with `dialog` runs and its page opens a dialog
- **THEN** the button is pressed when where it comes from, its whole text and the button are those of the script, and the run ends with an error when one of them is another

##### Example: what is pressed

- **GIVEN** `click #send` with `"dialog": {"from": "https://forms.example", "message": "確定送出？", "button": "好"}`
- **WHEN** the click opens a dialog whose heading is `來自「https://forms.example」：`, whose text is `確定送出？` and whose buttons are `取消` and `好`, or the page opens it a moment after the click is over
- **THEN** `好` is pressed once, the step is `ok`, and the next step runs

##### Example: one of the three is another

| The dialog | Pressed | Error |
|---|---|---|
| says `確定刪除？`, or `全部刪除。確定送出？`, or has a space behind the text | nothing | `dialogNotPressed` |
| comes from `https://forms.example.org`, or from `https://forms.example:8443` | nothing | `dialogNotPressed` |
| comes from `https://evil.example`, and the page writes `https://forms.example` into its text | nothing | `dialogNotPressed` |
| has `https://forms.example)` between the marks of the heading | nothing | `dialogNotPressed` |
| has no heading, or a third text | nothing | `dialogNotPressed` |
| has no button `好`, or two | nothing | `dialogNotPressed` |
| has a field to write in, also when its buttons cannot be seen yet | nothing | `dialogNotPressed` |
| is another one, and the right one comes a moment later | nothing | `dialogNotPressed` |

##### Example: a command that has not ended

- **GIVEN** `"within": 300`, and a command that has neither ended nor opened a dialog after 300 ms
- **THEN** the error is `dialogNotPressed`, it says that the command was stopped, and the process of the command is ended

##### Example: when nothing is pressed

| What happens | The step runs | Error |
|---|---|---|
| no dialog comes within the time | yes | `dialogNotPressed` |
| only another window has a dialog | yes | `dialogNotPressed` |
| the window cannot be read whole within the time | yes | `dialogNotPressed` |
| the window has a dialog before the step | no | `dialogNotPressed` |

##### Example: a tab that its window does not show

- **WHEN** the window of the step shows another tab
- **THEN** the step is not run, because the dialog of such a tab is not on the screen, and the error says so

##### Example: another tab by then

- **WHEN** the dialog is the right one, and the window shows another tab just before the press, or Safari does not say which one until the time is over
- **THEN** nothing is pressed, and the error is `dialogNotPressed`

##### Example: the window of the step

| Target of the run | Step | Looked at |
|---|---|---|
| none | `click #send --url work.example/b1` | the window that shows this tab |
| `--window-id 5822` | `click #send` | window 5822 |
| `--window-id 4711` | `click #send --profile Work` | the first window of `Work` |

##### Example: after the press

- **WHEN** the page opens a second dialog after the first was answered, also one that says the same, or one with another text or other buttons, also when only a part of it is seen
- **THEN** it is not answered, and the error is `dialogNotOver`
- **AND** a dialog that is still seen for a moment after the press is not pressed again, and the step is `ok` once it is gone
- **AND** when it is not known whether Safari took the press, the error is `dialogNotOver`; when it is known that it did not, `dialogNotPressed`; in both cases nothing is pressed again

##### Example: the same tab for both

| The step, which has a `dialog` | The command that runs |
|---|---|
| `click #send`, with the first tab of window 4711 in front | `click --window-id 4711 --tab-in-window 1 #send` |
| `click #send --profile Work` | the same with the tab that the first window of `Work` shows, and `--profile=Work` |
| `click #send --url work.example/b1` | `click #send --url work.example/b1` |

##### Example: a target that is not found

- **WHEN** no tab, or more than one, has the address of `--url`, and `onError` is `continue`
- **THEN** the step is not run, and the error is `dialogNotPressed`

##### Example: a step that fails while a dialog is open

- **WHEN** `click` fails with a timeout, `onError` is `continue`, and a dialog is open
- **THEN** nothing is pressed, the error is `dialogNotPressed` and has the error of the click, and the next step does not run

##### Example: a step that fails and a tab that is not shown

- **WHEN** `click` fails with a timeout, `onError` is `continue`, no dialog is seen, and the window shows another tab by then
- **THEN** the run ends, with `dialogNotPressed`, or with `dialogNotOver` after a press, because a dialog can be open in the tab of the step

##### Example: a step that fails before its dialog

- **WHEN** `click` finds no element and `onError` is `continue`
- **THEN** the error is that of the click, nothing is pressed, and the next step runs
- **AND** a command that the program refuses as it is written, as with an option that it does not have, fails in the same way, and no dialog is answered meanwhile; one that only tells about itself, as with `--help`, is `dialogNotPressed`

##### Example: what is refused before the run

- **WHEN** `dialog` belongs to `get url`, `documents`, `wait`, `snapshot` or `storage local clear`, lacks one of the three texts, has another key, or has a `from` such as `forms.example` or `https://forms.example/a`
- **THEN** the script is refused with `invalidStepSchema`, and nothing runs

##### Example: values in it

- **GIVEN** `"message": "送出 $n 號？"`, and `n` with the value `7`
- **WHEN** the dialog says `送出 7 號？`
- **THEN** the button is pressed
- **AND** when a name has no value, or a value that is known only during the run makes `from` no address, the step is not run and the error is `dialogNotPressed`; `script run` refuses an argument that does so before the first step

##### Example: the daemon

- **WHEN** a script has a step with a `dialog` and the daemon is available
- **THEN** the script is not sent to the daemon
