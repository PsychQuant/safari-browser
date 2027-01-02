# js-execution Specification

## Purpose

TBD - created by archiving change 'phase1-core-cli'. Update Purpose after archive.

## Requirements

### Requirement: Execute inline JavaScript

The system SHALL execute a JavaScript string in the target Safari document using AppleScript `do JavaScript ... in <document reference>` and print the result to stdout. The default target SHALL be `document 1`. Global targeting flags (`--url`, `--window`, `--tab`, `--document`) SHALL redirect JavaScript execution to the resolved document. Execution SHALL use document-scoped AppleScript reference so modal file dialog sheets on the front window do NOT block the query.

#### Scenario: Simple JS expression with default target

- **WHEN** user runs `safari-browser js "document.title"`
- **THEN** stdout contains the page title of `document 1` as a string

#### Scenario: JS returning object

- **WHEN** user runs `safari-browser js "JSON.stringify({a:1})"`
- **THEN** stdout contains `{"a":1}`

#### Scenario: JS in targeted document by URL

- **WHEN** Safari has two documents and user runs `safari-browser js --url plaud "window.location.href"`
- **THEN** stdout contains the URL of the document whose URL contains `plaud`
- **AND** SHALL NOT return the URL of any other document

#### Scenario: JS in targeted document by window

- **WHEN** user runs `safari-browser js --window 2 "document.title"`
- **THEN** stdout contains the title of the document belonging to window 2

#### Scenario: JS execution error in targeted document

- **WHEN** user runs `safari-browser js --url plaud "undefinedVar.prop"`
- **AND** the matched document evaluates the script and raises a reference error
- **THEN** the CLI exits with non-zero status and stderr contains the JavaScript error message
- **AND** SHALL NOT leak errors from any other document

#### Scenario: JS while front window has modal sheet

- **WHEN** Safari's front window has an open modal file dialog sheet
- **AND** user runs `safari-browser js "1+1"`
- **THEN** the command SHALL return `2` within the default process timeout
- **AND** SHALL NOT hang


<!-- @trace
source: multi-document-targeting
updated: 2026-04-13
code:
-->

---
### Requirement: Execute JavaScript from file

The system SHALL read a JavaScript file and execute its contents in the target document when `--file` flag is provided. Target resolution rules SHALL be identical to `js <code>` — the default target is `document 1`, and global targeting flags redirect to the resolved document.

#### Scenario: Execute from file with default target

- **WHEN** user runs `safari-browser js --file script.js` where `script.js` contains `document.title`
- **THEN** stdout contains the title of `document 1`

#### Scenario: Execute from file in targeted document

- **WHEN** user runs `safari-browser js --file script.js --url plaud`
- **THEN** the script runs against the document whose URL contains `plaud`

#### Scenario: File not found

- **WHEN** user runs `safari-browser js --file nonexistent.js`
- **THEN** the CLI exits with non-zero status and stderr contains a file-not-found error

<!-- @trace
source: multi-document-targeting
updated: 2026-04-13
code:
-->

---
### Requirement: Per-call result slot

A result that is not returned inline, whether from `js --large`, `js --output`, a `js` result over the inline limit, `get text`, `get html`, `snapshot`, or an `exec` step, SHALL be parked in the page in a slot named for that call alone and read back from it. Two calls on one page SHALL NOT read each other's result. When the call ends, whether it succeeded, found nothing, or failed, it SHALL try to remove the slot it made, either with the read of the last chunk, as "Checked chunk transfer" says, or with a script of its own. The removal is best effort: a failed removal SHALL NOT change what the call reports, and none is tried after a timeout. The call SHALL remove nothing it did not make, except an abandoned slot as described below.

When the result is not one of `js`, which also covers `js --large`, `js --output` and a `js` step of `exec`, nothing but the result is read from its slot. The script that stores such a result SHALL answer with its length, `len:<N>;`, and the length SHALL NOT be read again. When that answer is missing, has another form or says 0, the length SHALL be read from the slot, and the expression SHALL NOT be sent again. `js --large` and `js --output` read the progress and the error from the slot as well, so their length is always read from it.

A slot SHALL carry the time of its last use as a number of milliseconds in a property `u`, written when the slot is made and rewritten by every read of it (its length, its recorded error, its progress, each chunk). A call that makes a slot SHALL, in the same script and without an extra round trip, remove every property of `window` whose name starts with `__sbr_`, whose value is an object, and whose `u` is a number older than 600000 milliseconds before the time the page's `Date.now` reports. A page whose `Date.now` throws or answers anything but a finite number SHALL make the call remove nothing and stamp nothing. Nothing else SHALL be removed: a slot without `u`, a `u` that is not a number, and a property whose name does not start with `__sbr_` SHALL be left alone, as long as the page has not replaced `Object.keys` or `String.prototype.indexOf`: a page that did can make the call remove another property of that page, which the page could remove itself. The reclaiming is bounded, not guaranteed: it happens when a later call makes a slot, not on a timer, so abandoned slots stay until then or until the page is left. It also depends on the page's clock: a slot SHALL be treated as unused when the page's clock says so, so a clock moved forward by more than 600000 milliseconds, or a call that stalls that long between two of its round trips, lets another call remove a slot that is still in use.

#### Scenario: Another call stores in the middle of a read
- **GIVEN** call A has stored its result and is reading it back in chunks
- **WHEN** call B stores a different result in the same page before A's second chunk is read
- **THEN** A SHALL return its own result

#### Scenario: Two large results from the inline path
- **WHEN** two `js` calls on one page each produce a result over the inline limit
- **THEN** each SHALL be parked under a different name
- **AND** each call SHALL read only its own

#### Scenario: Nothing is left behind
- **WHEN** a large read succeeds, returns an empty result, or fails
- **THEN** the page SHALL hold no slot that call made
- **AND** the only property a call leaves on `window` SHALL be the counter `__sbn`, and only when it named a slot itself

#### Scenario: A timeout
- **WHEN** a step of a large read times out
- **THEN** the command SHALL report the timeout
- **AND** SHALL NOT make another round trip to remove the slot, because the page's main thread is busy and the removal would wait out a timeout of its own

#### Scenario: A call that is killed
- **WHEN** the process is killed, or a call is cancelled, before it removes its slot
- **THEN** the slot SHALL stay in the page
- **AND** when the slot has a stamp, the next call that makes a slot, once the abandoned slot has not been used for more than 600000 milliseconds, SHALL remove it

#### Scenario: An abandoned slot that is still young
- **GIVEN** a slot whose last use was less than 600000 milliseconds ago
- **WHEN** another call makes a slot
- **THEN** the young slot SHALL remain

#### Scenario: A long read keeps its slot
- **GIVEN** a call that reads a slot in many chunks over more than 600000 milliseconds of page time, each read less than 600000 milliseconds after the one before
- **WHEN** another call makes a slot during that time
- **THEN** the slot being read SHALL remain and the read SHALL return the whole result

#### Scenario: Two calls at the same moment
- **GIVEN** call A has made a slot and call B makes its slot a moment later
- **WHEN** B reclaims abandoned slots
- **THEN** A's slot SHALL remain

#### Scenario: Slots and properties that are not abandoned slots of this version
- **WHEN** a call reclaims abandoned slots in a page that has a slot without `u`, a slot whose `u` is not a number, and a property `other_x` with an old numeric `u`
- **THEN** none of the three SHALL be removed

##### Example: an infinite stamp

- **GIVEN** three slots whose `u` is `-Infinity`, `Infinity` and `NaN`
- **WHEN** another call makes a slot
- **THEN** the first is removed, since it is a number that is old, and the other two remain

#### Scenario: A page whose clock cannot be read
- **WHEN** the page's `Date.now` throws, or returns something that is not a finite number (a string, `NaN`, `Infinity`, `null`)
- **THEN** the call SHALL complete as usual
- **AND** no slot SHALL be removed because of it
- **AND** a slot made under that clock SHALL carry no stamp, so it is not reclaimed as long as it has none
- **AND** the first read of it after the clock can be read again SHALL stamp it, and from then on it is as any other slot

##### Example: the clock comes back

- **GIVEN** two slots that were made while `Date.now` answered `Infinity`, and a clock that works again
- **WHEN** one of them is read, more than 600000 milliseconds pass, and another call makes a slot
- **THEN** the slot that was read is removed, and the other one remains

#### Scenario: A clock that stands still or runs behind
- **WHEN** the page's `Date.now` is replaced by a constant that is not later than the stamps of the slots in the page
- **THEN** no slot SHALL be removed because of it

#### Scenario: A clock that moves forward
- **GIVEN** a slot stamped at one time, and a page whose `Date.now` then reports a time more than 600000 milliseconds later (fake timers, a constant set in the future, a system clock that jumped)
- **WHEN** another call makes a slot
- **THEN** the slot SHALL be removed even if its call is still reading it
- **AND** that call SHALL report an incomplete transfer or that the page was replaced, and SHALL NOT run the code again

#### Scenario: A call that stalls beyond the retention
- **GIVEN** a call that has made its slot and does not make its next round trip for more than 600000 milliseconds of page time
- **WHEN** another call makes a slot in that time
- **THEN** the slot SHALL be removed
- **AND** `js` in any of its paths, and a chunk read of any call, SHALL report an incomplete transfer or that the page was replaced
- **AND** `get text`, `get html`, `snapshot` and `exec`, whose own slot is gone between the store and the length read, SHALL report an incomplete transfer, as when the page was replaced at that moment, and SHALL NOT print an empty result or exit with status 0 (#272)

#### Scenario: A slot of the call's own that is gone before its length is read
- **GIVEN** `get text`, `get html`, `snapshot` or an `exec` step that parks its result in a slot it made
- **WHEN** the length read answers that no length is set, and a read of the slot's progress then answers that the slot is gone (the page was replaced between the store and the length read, or the slot was reclaimed)
- **THEN** the command SHALL fail with an incomplete-transfer error and SHALL NOT run the expression again (#272)
- **AND** when the slot is there but holds no result, the expression threw, and the command SHALL fail with an error that says so and print nothing (#569)
- **AND** an expression whose result is the empty string (length 0) SHALL print nothing and exit with status 0, with no read of the progress

#### Scenario: The wrappers do not hide page globals
- **GIVEN** a page with globals named `s`, `r`, `m` and `k`
- **WHEN** the code of `js` (the inline wrappers and `js --large`), of a `js` whose result is parked in a slot, or of the fallback of `get text` reads them
- **THEN** it SHALL read the page's values, because no wrapper declares a variable in the scope of the user's code: the inline wrappers pass the code as the argument of a function that has the result as its parameter, and build the message of a thrown value in a function of its own (#259)
- **AND** in each of the four forms of `js` (inline or `--large`, expression or statement) `arguments` is the one name that stays hidden, because a function of the wrapper binds it: the enclosing function in the expression forms, the function the code becomes in the statement forms, so a page global of that name is not what the code reads. This clause is about `js` and the `js` steps of `exec`, which run code in the same way: the fallback of `get text` evaluates the code in a store script at the top level; what `arguments` is there is not specified here
- **AND** the behaviour of code whose parentheses do not balance (an early `)` that turns the rest into more arguments) is deliberately not part of this requirement: the wrappers do not delimit the code, so the text is parsed together with the wrapper's own text, and whatever that parses as is what runs (nothing runs when it does not parse); `js` and `js --large` can give different results for an early `)` (`'A'), ('B'` gives `A` inline and `B` with `--large`), and fixing one result here would turn an implementation detail into a commitment. What it does today is recorded in the `CHANGELOG.md` entry of #259; the inline wrappers' side of it is pinned by checks 1 to 3 of `JSInlineProtocolTests.testWhatChangedWithTheCallArgumentShape`, and the `--large` wrappers are checked only for what compiles (`testTheHintAgreesWithTheLargeWrappersOnWhatCompilesInEachForm`), not for what the code returns

#### Scenario: A page that does not define `r` or `m`
- **GIVEN** a page with no global named `r` or `m`
- **WHEN** the code of an inline `js` reads one of them, or assigns to one
- **THEN** reading the name SHALL be an error (`Can't find variable`), except under `typeof`, which answers `undefined` as in the console, and the assignment SHALL create the page global, as in the console, because the wrapper no longer has a local of that name
- **AND** before #259 the read gave the wrapper's own `undefined` and the assignment went to the wrapper's local; an ordinary name the page does not define, for example `zz`, was an error before as well

#### Scenario: A page that stubs its clock or random source
- **WHEN** the page's `Date.now` and `Math.random` are replaced by constants, or its counter `__sbn` is set to a negative or non-numeric value
- **THEN** a result parked by the inline wrapper SHALL still be named uniquely and in the accepted shape

#### Scenario: A slot name that is not the expected shape
- **WHEN** an inline wrapper's reply names a slot with anything other than `__sbr_` followed by 8 to 64 characters of `[0-9a-z]`
- **THEN** the CLI SHALL NOT use the name in any script
- **AND** SHALL report an error without running the code again


<!-- @trace
source: fix-pr-717-review
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/SaveImageCookieSlotTests.swift
  - CLAUDE.md
  - Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
  - Tests/SafariBrowserTests/TransferBudgetTests.swift
  - Tests/SafariBrowserTests/ResultSlotGoneTests.swift
-->

---
### Requirement: Checked chunk transfer

Each chunk of a result read from a slot SHALL carry the position at which it ends and SHALL end in a marker that is not whitespace. The CLI SHALL accept a chunk only if the reply has that shape, the position lies after the chunk's start and not beyond the announced total, and the text has exactly the announced number of UTF-16 units. Anything else SHALL be an error, never a shorter result.

For a large result that is not one of `js` in any form, a `js` step of `exec` included, the script that reads the last chunk SHALL also remove the slot, and its reply SHALL report whether the slot was removed: a `+` before the position says that it was, and a reply without it that it was not. After a `+` no script SHALL be sent to remove the slot; without it the slot SHALL be removed by a script of its own. Only the reply to a script that was to remove the slot can have the `+`; before any other chunk it is an error. The text and the position SHALL be checked in the same way with and without it. `js` in any form, `save-image --with-cookies` and `save-pdf` SHALL remove their slot with a script of its own.

#### Scenario: The slot is gone
- **WHEN** the slot is removed or replaced between the length read and a chunk read, and the tab's URL is the one it had before the code ran
- **THEN** the command SHALL fail with a message that the transfer was incomplete and that the code was not run again
- **AND** SHALL NOT print the chunks read so far as the result

#### Scenario: The page was left
- **WHEN** the slot is gone because the code navigated the page, so the tab's URL is not the one it had before
- **THEN** the command SHALL report the navigation on stderr and succeed without a value, as it does for every other navigation (#82), also when the new page no longer matches the `--url` pattern the target was chosen with
- **AND** when another tab of the window was closed, moved or navigated meanwhile, it cannot be told that this tab navigated, and the command SHALL fail (the document-targeting specification has the rule)

##### Example: other tabs, between the length and the first part

- **GIVEN** `js --large --window 1 --tab-in-window 1` whose code gives 300,000 characters in tab 1 of three
- **WHEN** after the length of the result was read, and before its first part, tab 1 goes to `https://elsewhere.example/home`, and either a new tab was opened or tab 3 went to another address
- **THEN** the navigation is reported and the exit code is 0 with the new tab, and the command fails when tab 3 changed

#### Scenario: A chunk boundary falls between the halves of a surrogate pair
- **WHEN** a chunk would end between a high and a low surrogate
- **THEN** it SHALL end one unit earlier and the next chunk SHALL start at the pair
- **AND** the result SHALL contain the character intact

#### Scenario: Whitespace at the edge of a chunk
- **WHEN** a chunk starts or ends in spaces or newlines
- **THEN** they SHALL be part of the result, whether the answer travels through `osascript` or through the daemon

#### Scenario: The result's last newline
- **WHEN** a large result ends in one newline
- **THEN** the printed output SHALL equal what the stateless path printed before this requirement: that newline is not part of the output

#### Scenario: A lone surrogate
- **WHEN** a result contains an unpaired UTF-16 surrogate
- **THEN** it SHALL be replaced by U+FFFD before the result is stored
- **AND** the command SHALL NOT fail for it

#### Scenario: A frame whose text is not the announced length
- **WHEN** a reply's text has a different number of UTF-16 units than its position announces
- **THEN** the command SHALL fail

#### Scenario: The last chunk says whether the slot was removed
- **WHEN** the last chunk of a large result that is not one of `js` is read
- **THEN** a script that removes the slot follows only when the reply does not say that it was removed

##### Example: the scripts of a result

- **GIVEN** a result of 7 characters, and one that is 3 characters longer than a chunk
- **WHEN** it is read as `get text` reads a large text
- **THEN** two scripts are sent for the first, the store and the chunk, and three for the second, and no slot is left in the page

##### Example: a slot that the page keeps

- **GIVEN** a page that made the slot permanent, so that it cannot be deleted
- **WHEN** the last chunk is read
- **THEN** the reply has no `+`, one script to remove the slot follows, and the result is whole

##### Example: the answer of the store is lost

- **GIVEN** a store that ran and whose answer came back empty
- **WHEN** the call goes on
- **THEN** the length is read from the slot, the result is whole, and the expression ran once


<!-- @trace
source: fix-pr-717-review
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/SaveImageCookieSlotTests.swift
  - CLAUDE.md
  - Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
  - Tests/SafariBrowserTests/TransferBudgetTests.swift
  - Tests/SafariBrowserTests/ResultSlotGoneTests.swift
-->

---
### Requirement: --output keeps its file when there is no result

`js --output <file>` SHALL write the file only when there is a result to write. When the code navigated the page away, so that there is none, the command SHALL fail, name the file in its message, and leave the file as it was.

#### Scenario: The code navigates and the file already exists
- **GIVEN** `<file>` holds earlier content
- **WHEN** `js --output <file>` runs code that navigates the page
- **THEN** the command SHALL exit non-zero after reporting the navigation
- **AND** `<file>` SHALL still hold the earlier content (before this requirement it was truncated to zero bytes and the command exited 0)

#### Scenario: The code navigates and nothing is written to the screen either
- **WHEN** `js --large` (without `--output`) runs code that navigates the page
- **THEN** the command SHALL report the navigation and exit 0 with no value, as before

---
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

---
### Requirement: Safari gives no id for the windows of a profile

When Safari gives no id for a window (`missing value`) and `--profile P` is given, a target that `js`, `save-pdf` or a command that runs code in the page (`click`, `fill`, `get` with a selector and the rest) resolved within P is a position in Safari's own order of the windows. That position SHALL be used as it is: it SHALL NOT be counted within P once more, neither for the code, nor for the reads of its result, nor for the reads of the address that tell whether the page navigated. The position names no window for good: a window that is raised or closed while the command runs can take its place, as with any target without a window id.

#### Scenario: Safari gives no id for the windows of a profile

- **WHEN** `js` runs with `--profile P`, and Safari gives no id for the windows
- **THEN** the code runs once, in the window that the target names within P
- **AND** no other window is read except in the list of the windows

##### Example: the window the code runs in

- **GIVEN** three windows without ids, of the profiles 工作, P and P, and `js`, `js --large` and `js --output` with `--profile P`

| Target | Runs in Safari's window |
| ------ | ----------------------- |
| none, `--window 1`, or `--window 1 --tab-in-window 2` | 2 |
| `--window 2`, or `--window 2 --tab-in-window 1` | 3 |
| `--document 2`, or `--url w2.example --first-match` | 2 |

##### Example: a click

- **GIVEN** window 1 of the profile `Home`, and the windows 2 and 3 of `Work`, none with an id, and `https://a.example/` only in window 2
- **WHEN** user runs `safari-browser click a --url a.example --profile Work`
- **THEN** the click goes to window 2, and nothing is sent to window 3 (#573)

##### Example: the later steps

- **GIVEN** the same windows
- **WHEN** `get value` reads a value in parts there, `find text … click` acts on what it found, or `snapshot` asks once more
- **THEN** every step goes to window 2

---
### Requirement: A script reaches Safari with its characters as they are

The characters of an argument (the code of `js`, the text of `fill` and `type`, a selector, a key) SHALL reach the page as they were given, with and without a daemon, inside MCP and outside. A character that Unicode can also write as a letter and a mark (`é`, `が`, `한`) SHALL NOT be taken apart, and one that was given apart SHALL NOT be put together. This holds for every program that the CLI starts: `osascript`, which reads its script from its standard input, and a step of `exec` or `script run` that runs as a command of its own (#566). Outside of MCP such a program SHALL be started as Foundation's `Process` starts it: with the same environment, folder, streams, signals, group and open files, it ends in the same way, and it is not started in the same cases. There are two exceptions, a closed list. The characters of its arguments, and those of an environment that it is given instead of the one of its parent, are as they were given. And a NUL in an argument or in such an environment is an error, for which `Process` ends the whole program; this error and this care for the characters are the same inside MCP. A program that is given no environment SHALL get the one of its parent byte for byte, inside MCP as well: also bytes that are no text, an entry without a name or without `=`, and a name that is there twice. For a stream that is closed it gets the null device.

#### Scenario: A script reaches Safari with its characters as they are

- **WHEN** a command has a text with such characters
- **THEN** the program that runs its script gets the same bytes in UTF-8

##### Example: without a daemon

| Argument | The child gets |
| -------- | -------------- |
| `é` as U+00E9 | U+00E9 |
| `が` as U+304C | U+304C |
| `한` as U+D55C | U+D55C |
| `e` and U+0301 | `e` and U+0301 |

#### Scenario: A program is started as Foundation starts it

- **WHEN** the CLI starts a program outside of MCP
- **THEN** the program sees what it sees when `Process` starts it

##### Example: what a program sees

- **GIVEN** a program that writes down its arguments, environment, folder, group, signals, streams and open files, and one that ends with a status or by a signal
- **WHEN** each of the two starts it with the streams of the parent, with none, with the null device, with pipes, with a file and with streams that are closed, with and without an environment of its own, also one with a name that is empty or has `=`, and while the parent ignores and blocks signals
- **THEN** both programs write the same and end the same
- **AND** neither starts a file that is not there, a folder, or a file that is no program

##### Example: an environment that is no text

- **GIVEN** a parent whose environment is `=without a name`, `NO EQUALS SIGN`, `TWICE=1`, `TWICE=2`, `BYTES=a` with the bytes FF 62 behind it, an entry whose name is the byte FE, and `K=é` with U+00E9
- **WHEN** each of the two starts `/usr/bin/env` without an environment of its own
- **THEN** both print these entries, in this order and with these bytes

##### Example: a NUL in what it is given

- **GIVEN** an argument, or a name or a value of an environment, with a NUL
- **WHEN** the CLI starts a program with it, inside MCP or outside
- **THEN** it is an error and nothing is started

---
### Requirement: The text of a page in an error does not act on the terminal

A page chooses the text of what it throws, and of its elements. In the error of a command, a text that comes from the page SHALL have no control character in it (#581). Each of these characters SHALL be shown as an escape: the C0 controls, line breaks and tabs included, DEL, the C1 controls, U+2028 and U+2029, and the characters that turn the direction of a text (U+061C, U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069). A line break is `\n`, a carriage return `\r`, a tab `\t`, and any other one `\u{…}` with its number in hexadecimal digits. All other characters SHALL stay as they are, quotation marks and backslashes included (the name of an element that is no frame is in small letters), so a text that is escaped twice is the same as one that is escaped once.

The texts of the page are these, a closed list:

- What it threw, in `JavaScript error: `, its message in the error of `upload --js`, with `--frame` too, what it threw in that of `save-image --with-cookies`, and in that of a selector which `screenshot --element` or `save-image` cannot use.
- The name, the id, the classes and the text of an element that such an error names or lists.
- The address of a resource in the errors of `save-image`, and its scheme by itself.
- The titles of the windows that `screenshot` cannot tell apart.

The texts of the tool in the same error, such as the hint about `eval()`, SHALL stay as they are, and SHALL be chosen by what the page said, before it is escaped. The text that a command prints on stdout as its answer SHALL be the one that the page gave, without escapes. A listing with one line for each thing, as `snapshot`, `documents` and `tabs` print, is no such answer: what the page wrote in it has escapes (requirement "One line for each element" of `snapshot`). The messages that `console` and `errors` print are none either (requirement "A message of a page is told from the next one" of `debug-tools`). An answer whose text begins with a character that joins the one in front of it, such as a combining accent, SHALL be read as an answer.

#### Scenario: A page throws control characters

- **WHEN** a command fails with a text of the page in its error
- **THEN** the text has escapes in place of its control characters

##### Example: the error of each kind of command

- **GIVEN** a page that throws a text with ESC, a line break, BEL, U+009B, U+202E and U+2028 in it
- **WHEN** `js`, `js --large`, `click`, `click --mark-tab`, `get text` and `is exists` run
- **THEN** each error ends with `\u{1B}`, `\n`, `\u{7}`, `\u{9B}`, `\u{202E}` and `\u{2028}` in the place of these characters

##### Example: an ordinary message

- **GIVEN** a page that throws `Can't find "a\b"` and text in other scripts
- **WHEN** `js` and `js --large` run
- **THEN** the message is what the page said, character by character
- **AND** the hint about `eval()` keeps its line breaks

##### Example: what a command prints

- **WHEN** the code of `js` or `js --large` answers with such a text
- **THEN** stdout has it as the code gave it, character by character, and the line end behind it as before

##### Example: a text that is shown twice

- **WHEN** a text that has been escaped is escaped again
- **THEN** it does not change

##### Example: the texts of an element

- **GIVEN** a page that answers a selector which is not valid, an element without an address, an element that is not supported, or several elements, with control characters in its texts
- **WHEN** `screenshot --element` or `save-image` reads the answer
- **THEN** the error has escapes in their place

##### Example: the titles of windows

- **GIVEN** two windows with the same bounds and the same title, which has control characters in it
- **WHEN** `screenshot --window 1` cannot tell them apart
- **THEN** the error lists the titles with escapes in their place

##### Example: a check of a script

- **WHEN** the code of a `before` or an `after` throws such a text
- **THEN** the error of the check has each escape once: `\n`, and not `\\n`

##### Example: upload and save-image

- **WHEN** the page throws an error with such a message while `upload --js` puts the file in the field, or `save-image --with-cookies` runs
- **THEN** the error has escapes in the place of its control characters


<!-- @trace
source: idd-667-page-log
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/ErrorsCommand.swift
  - Tests/SafariBrowserTests/SnapshotLineTests.swift
  - README.md
  - Tests/SafariBrowserTests/PageLogTests.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/Utilities/PageLog.swift
  - Sources/SafariBrowser/Utilities/TerminalText.swift
  - Tests/SafariBrowserTests/NamedScriptTests.swift
  - Sources/SafariBrowser/Scripts/ScriptSecrets.swift
  - CHANGELOG.md
-->

---
### Requirement: UTF-8 file size diagnostic

A successful js --output SHALL report the file size in UTF-8 bytes on stderr.

#### Scenario: Non-ASCII JavaScript output

- **WHEN** a result contains Han characters, combining marks and emoji
- **THEN** the file contains the original bytes, stdout stays empty and the diagnostic agrees with the file size.

<!-- @trace
source: idd-619-output-bytes
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/ResultSlotCommandTests.swift
  - Sources/SafariBrowser/Commands/JSCommand.swift
-->
