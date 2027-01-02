## ADDED Requirements

### Requirement: The last messages of a page

`console --tail N` and `errors --tail N` SHALL print the last N messages that were captured, in the order they were captured and in the form they have without `--tail`. N counts messages, not lines: a message with several lines is one. N is a whole number from 0. With 0 nothing is printed, and with more than were captured every message is. Like a read without `--tail`, this SHALL leave the captured messages in the page. Each command SHALL refuse a negative N, and `--tail` together with `--start` or `--clear`, before it reaches Safari.

#### Scenario: Fewer messages than were captured

- **WHEN** a page has more messages than N
- **THEN** the last N are printed, and a later read without `--tail` prints all of them

##### Example: what is counted

- **GIVEN** the messages `old`, `two` with a second line `lines`, and `last`, in the buffer of `console` or of `errors`

| `--tail` | Printed |
| -------- | ------- |
| 0 | nothing |
| 1 | `last` |
| 2 | `two`, `    lines` and `last`, each on a line |
| 99 | all three messages |

#### Scenario: Nothing was captured, with --tail

- **WHEN** no message was captured
- **THEN** nothing is printed

#### Scenario: A count or a combination that is refused

- **WHEN** `console` or `errors` is given `--tail=-1`, `--tail 1.5`, `--tail 1 --clear` or `--tail 0 --start`
- **THEN** it exits with a non-zero status, and nothing is captured, cleared or read
