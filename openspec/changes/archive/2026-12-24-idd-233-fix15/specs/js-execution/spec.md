## MODIFIED Requirements

### Requirement: Execution evidence for the code `--large` and `--output` run

For `js --large` and `js --output`, the slot SHALL also say whether the user's code started. The wrapper SHALL mark the slot before it evaluates the code and SHALL mark only a slot that exists. Whether to try the other form, and whether to run anything again, SHALL be decided from the slot (not marked; marked; gone), never from the absence of a result.

#### Scenario: The expression form does not parse
- **WHEN** the code is a statement and the expression form of the wrapper does not parse
- **THEN** the slot SHALL still be there and unmarked
- **AND** the statement form SHALL be tried, and the code SHALL run once

#### Scenario: Neither form parses
- **WHEN** the slot is unmarked after both forms
- **THEN** the command SHALL report a syntax error and the code SHALL NOT have run

#### Scenario: The page is replaced by a reload of the same address
- **WHEN** the code started and the page was replaced, so the slot is gone, and the tab's address is the one it had before the code ran
- **THEN** the command SHALL fail with a message that it cannot be known whether the code ran and that it was not run again
- **AND** SHALL NOT try the other form
- **AND** `--output` SHALL leave its file as it was

#### Scenario: The page is replaced by a navigation
- **WHEN** the slot is gone and the tab's address is not the one it had before
- **THEN** the command SHALL report the navigation and succeed without a value (#82)
- **AND** when another tab of the window was closed, moved or navigated meanwhile, it SHALL fail as for a reload, because it cannot be told that this tab navigated (the document-targeting specification has the rule)
- **AND** when the code is not known to run, because it parses in neither form here or is too long to be checked, it SHALL fail as well, unless the length of its result had been read (the document-targeting specification has the examples)

##### Example: other tabs, before the code has answered

- **GIVEN** `js --large --window 1 --tab-in-window 1` whose code gives 300,000 characters in tab 1 of three
- **WHEN** before the code has answered, tab 1 goes to `https://elsewhere.example/home`, and either a new tab was opened or tab 3 went to another address
- **THEN** the navigation is reported and the exit code is 0 with the new tab, and the command fails when tab 3 changed

#### Scenario: What was thrown, whatever it is
- **WHEN** the code throws a string, `null`, `undefined`, a number, a symbol, an object without `message`, an object without a prototype, or an `Error`
- **THEN** the command SHALL fail with `JavaScript error: <text>`, the same text the plain path reports
- **AND** an error whose message is empty SHALL still be an error
- **AND** the code SHALL have run once

#### Scenario: An answer that is not understood
- **WHEN** the read of how far the call got comes back empty, lost, with a tail that is neither `undefined` nor a length, or in a form the CLI does not know
- **THEN** it SHALL be treated as a page that was replaced, and the code SHALL NOT be run again
- **AND** only the exact answer for a slot that is there and unmarked SHALL let the other form be sent

#### Scenario: A message that cannot be read back
- **WHEN** the code throws and the message is too long to read in one answer, starts with a combining mark, or cannot be turned into text
- **THEN** the message SHALL be cut, read by Unicode scalar, or replaced by a fixed text, so that it is reported
- **AND** if it still cannot be read, the command SHALL fail saying that the code threw and what it threw could not be read back, never exit 0 with an empty result

#### Scenario: A result that was recorded and not read back
- **WHEN** the slot holds a result of two or more units and nothing came back (a read was lost)
- **THEN** the command SHALL fail with a transfer-incomplete message and SHALL NOT print nothing and exit 0

#### Scenario: A result that is one newline
- **WHEN** the code returns exactly one newline
- **THEN** the command SHALL succeed and print nothing, as the one newline the output has always lost

#### Scenario: Only the form that compiles is sent
- **WHEN** the code compiles as exactly one of the two forms in the command's own JavaScript engine
- **THEN** only that form SHALL be sent
- **AND** when neither compiles there, or the code is longer than 1,000,000 units, both SHALL be tried, expression first, the second only if the slot shows the first never started

#### Scenario: A read that fails
- **WHEN** the read of the length, the error or the progress fails or times out
- **THEN** the command SHALL fail with that error and SHALL NOT run the code again

#### Scenario: Code that throws and then navigates
- **WHEN** the code throws and the page is replaced at another address before the error is read
- **THEN** the command SHALL report the navigation and succeed without a value (the error went with the old document)

#### Scenario: Started, no result, no error
- **WHEN** the slot is marked, holds no result and no error
- **THEN** the command SHALL fail and SHALL NOT run the code again
