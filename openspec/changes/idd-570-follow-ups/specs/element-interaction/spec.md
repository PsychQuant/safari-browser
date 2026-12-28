## MODIFIED Requirements

### Requirement: A command that acts on the page fails when the page says nothing

Safari answers nothing for code that throws and for a tab that runs no script, as one that is still loading. So an answer of nothing SHALL NOT count as a success (#569). A command that acts on the page through its code SHALL fail with an error which says that the page gave no answer and that it is not known whether the action was done, and SHALL NOT try again. When `click` with a marker gets no answer to the mark, the error SHALL say that nothing was done, because the click was not sent (tab-ownership-marker, "The click goes to the marked tab"). What the code throws, for a selector that is not valid for one, SHALL be the error of the command, as `JavaScript error: ` and what the page said.

This holds for these commands, a closed list: `click`, `dblclick`, `fill`, `type`, `select`, `check`, `uncheck`, `focus`, `hover`, `highlight`, `scrollintoview`, `drag`, `scroll`, `press`, `mouse` with each of its subcommands, `set media`, `storage local` and `storage session` with `set`, `remove` and `clear`, `cookies` with `set` and `clear`, and `console` and `errors` with `--start` and `--clear`. It holds for a step of `exec` with one of these commands too, whoever runs the step. It does not hold for `back`, `forward` and `reload`, which leave the page, and for `find`.

A selector that is valid and matches nothing is the error about an element that was not found, as before.

#### Scenario: The page says nothing

- **WHEN** a command of the list runs and the page does not say that the action was done
- **THEN** the command fails

##### Example: a page that is still loading

- **GIVEN** a tab that runs no script yet
- **WHEN** a command of the list runs on it, `click "#x"` for one
- **THEN** the error says that the page gave no answer, so it is not known whether this was done
- **AND** the code was sent once

##### Example: a selector that is not valid

- **WHEN** `click "a["` runs, or another command that takes a selector, of this list or of that in "An empty value is told from no answer" of `page-info`
- **THEN** the error is `JavaScript error: SyntaxError: ` and what the page says about the selector, and nothing is printed

##### Example: what the page throws

- **WHEN** `storage local set k v` runs and the storage is full
- **THEN** the error has what the page threw
- **AND** the same holds for `mouse move 500 2` where no element is

##### Example: a step of a script

- **WHEN** a step `click`, `fill`, `type`, `press` or `storage local set` of `exec` runs in the daemon, on a tab that runs no script yet
- **THEN** the step fails with that error
