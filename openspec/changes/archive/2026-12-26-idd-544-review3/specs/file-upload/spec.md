## MODIFIED Requirements

### Requirement: Upload command preserves 10 MB JS hard cap under targeting flags

The system SHALL enforce the existing 10 MB hard cap on `--js` execution path (established by #24) regardless of targeting flags. An upload without `--native` and `--allow-hid` takes that path, so the cap holds for it too; the error SHALL name `--native`, and say that it needs Accessibility and brings Safari to the front (#494). The command that the error suggests SHALL have the selector and the file as it was given, each as one word in single quotes and behind `--`, so that it means the same when it is copied into sh, bash or zsh, whatever the file is called; one with a control character in it, such as a line break, SHALL be left out for the word `SELECTOR` or `FILE`, and the pattern of the tab is the word `PATTERN`; a shell reads a name in `<` and `>` as a redirection (#552).

#### Scenario: A large file without --native is refused

- **WHEN** user runs `safari-browser upload "input" "/tmp/131MB.mp3" --url plaud` without `--native` and `--allow-hid`
- **THEN** the command fails before anything is sent to Safari, and the error names `--native`

#### Scenario: A command that an error suggests

- **WHEN** the error of a file above 10 MB suggests `safari-browser upload --native …`
- **THEN** a shell that reads the line gets exactly the selector and the file that were given, and runs nothing of them

##### Example: a name with quotes and a command in it

- **GIVEN** the selector `input[name="f"]` and a file that is called `$(printf x)`, followed by a backtick, a `"`, a `'` and a backslash
- **WHEN** the line is given to `/bin/sh`
- **THEN** its words are `upload`, `--native`, `--url`, the pattern, `--`, the selector and the name of the file, as they were given; for a name with a line break the line has `FILE`, and for a selector with one `SELECTOR`

##### Example: names that a reader of whole characters gets wrong

- **GIVEN** a file that is called `x'` with a combining accent behind the quote, followed by `;echo INJECTED;'`, and one that is called `-big.bin`
- **WHEN** the line is given to `/bin/sh`, and its words to the command
- **THEN** nothing is run but the command, and it gets the two names as they are
