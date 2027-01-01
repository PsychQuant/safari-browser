# window-enumeration Specification

## Purpose

Defines how the system enumerates Safari's windows and tabs in one AppleScript round trip, the structured form that enumeration returns on both execution paths, and how its output is decoded. Every targeting command, `documents`, `tabs`, `tab` and `open` act on this enumeration, so page-controlled text (tab titles, window names, URLs) must never be able to add, remove or alter a row.

## Requirements

### Requirement: The window enumeration returns one structured record per window

The window enumeration script SHALL return an AppleScript list with one item per Safari window, in Safari's window order. Each item SHALL be a list of exactly six elements: the window's 1-based index, its window id (an integer; `missing value` only for a window with no tabs whose id cannot be read, or when Safari itself answers `missing value`), its window name (text, or `missing value` on the same terms), the index of its current tab, the list of its tabs' URLs, and the list of its tabs' names. A window with no tabs SHALL be emitted with the same six elements, current-tab index 0 and two empty lists, so the enumeration stays dense. For a window with tabs, an id that cannot be read, or a name before the titles of one reading are there, SHALL fail the enumeration with the AppleScript error, not produce `missing value`; what a name that cannot be read after that does, "A title does not decide the profile" says. When Safari has no windows the script SHALL return an empty list. Tab titles, window names and URLs SHALL appear only as text values inside these lists; the script SHALL NOT join them into text with separator characters, and SHALL NOT process them character by character or replace any of their characters; comparing two whole URL lists, or two window names, for equality, as below, is not such processing. One reading of a window SHALL be: its name and the number of its current tab; its tab URLs and names with whole-window reads, the URLs once more and compared case-sensitively, tried twice at most, with per-tab reads only when no stable whole-window read was obtained; then its name and the number of its current tab once more. The script SHALL NOT send more Apple events for a reading than this. It makes one reading of a window, and another only as "A title does not decide the profile" says, with one count of the tabs in between and none after the last. A window whose first read of the id raised has its tabs counted by its position and, once the id is there, by the id as well, so twice before the first reading.

#### Scenario: a window with three tabs

- **WHEN** Safari has one window with id 4711, named `個人 — Example`, whose second of three tabs is current
- **THEN** the script returns `{{1, 4711, "個人 — Example", 2, {url1, url2, url3}, {name1, name2, name3}}}`

#### Scenario: a window with no tabs keeps its slot

- **WHEN** Safari's second of three windows has no tabs
- **THEN** the second item is `{2, id, name, 0, {}, {}}` and the third item's first element is 3

#### Scenario: no windows

- **WHEN** Safari has no windows
- **THEN** the script returns `{}`

#### Scenario: one reading and the next

- **WHEN** a window with tabs is read
- **THEN** its name is read twice for each reading, and its tabs are counted once before each reading, when its id is read at the first try

##### Example: names and counts

| The name | Readings | Reads of the name | Counts of the tabs |
| -------- | -------- | ----------------- | ------------------ |
| stays | 1 | 2 | 1 |
| changes once | 2 | 4 | 2 |
| changes every time | 3 | 6 | 3 |

---
### Requirement: Both execution paths produce the enumeration in AppleScript source form

The system SHALL obtain the enumeration as AppleScript source form text: strings in double quotes with `"` written as `\"` and `\` written as `\\` and every other character written as itself, lists in braces with items separated by `, `, integers in decimal, and `missing value`. The stateless path SHALL run the script with `osascript -s s`. The daemon path SHALL convert the result descriptor into the same text, for `applescript.execute` requests that carry `"resultForm": "sourceForm"` and for the in-process runner used by `exec.runScript`. For the same result made of lists, text, AppleScript integers and `missing value` (the kinds the enumeration returns), the two paths SHALL produce byte-identical text, including the treatment of unpaired UTF-16 surrogates: a string is split at each `"` and `\`, and each part is cut at its first unpaired surrogate, as `osascript -s s` does. Other kinds of value (reals, booleans, raw `utf8` or `TEXT` data) SHALL decode to a value the enumeration decoder rejects on both paths; raw data of integer type is the one kind the daemon cannot tell from an integer. An `applescript.execute` request without `resultForm` SHALL keep returning the result's string value; a `resultForm` that is present but is not the string `"sourceForm"` SHALL be answered with `status: error`, `errorKind: badRequest`. The daemon path SHALL be used only with a daemon whose handshake announces the `"sourceForm"` capability (requirement "Client requires a capability before sending a request that needs it" of `persistent-daemon`); a daemon from before this change, which can pass the version check (#320), SHALL receive no request, and the system SHALL print one `[daemon fallback: …]` line naming `safari-browser daemon stop` and then `safari-browser daemon start` and run the script on the stateless path. An empty answer from a daemon that announced the capability SHALL NOT be rerun; it reaches the decoder, which rejects it.

#### Scenario: a title with separators, quotes and line breaks

- **WHEN** a script returns a list holding a string with U+001D, U+001E, `"`, `\`, CR, LF and a combining mark after a quote
- **THEN** the text from `osascript -s s` and the text converted from the `NSAppleScript` descriptor are byte-identical
- **AND** decoding either text yields the original string

#### Scenario: an unpaired surrogate

- **WHEN** a script returns the string `A`, U+D83D, `B`
- **THEN** both paths produce `"A"`

##### Example: unpaired surrogates

| String (UTF-16) | Source form on both paths |
| --- | --- |
| `0041 D83D 0042` | `"A"` |
| `0022 D83D 0022` | `"\"\""` |
| `0041 D83D DE00 0042 D800` | `"A😀B"` |
| `DC00 0042` | `""` |

#### Scenario: a daemon request without a result form

- **WHEN** a client sends `applescript.execute` without `resultForm` for a script that returns text
- **THEN** the response's output is the text, unquoted, as before

#### Scenario: a daemon from before this change

- **WHEN** daemon mode is on and the daemon's handshake does not announce `"sourceForm"`
- **THEN** no request is sent to it, the system prints one `[daemon fallback: …]` line naming `safari-browser daemon stop` and `safari-browser daemon start`, runs the enumeration with `osascript -s s`, and decodes that result

#### Scenario: a result form that is not a string

- **WHEN** a client sends `applescript.execute` with `"resultForm": true`
- **THEN** the response is `status: error` with `errorKind: badRequest`

---
### Requirement: The enumeration decoder fails closed

The system SHALL decode the enumeration text into windows and tabs only when every check below holds, and SHALL otherwise refuse it with `SafariBrowserError.windowEnumerationCorrupt(reason:kind:)` (`kind` defaults to the shape problem), without returning any window. A refused list fails the command; the one exception is stated below, with the check it belongs to. The checks: the text parses as AppleScript source form and is a list (an empty text is not a list); every item is a list of six elements; each item's first element is an integer equal to its 1-based position; the window id is an integer or `missing value`; the window name is text or `missing value`; the current-tab index is an integer; the URL and name lists are lists of equal length whose items are text or `missing value`; a window with no tabs has current-tab index 0 and a window with tabs has a current-tab index of at least 1; no two windows report the same window id. The script produces two windows with one id only while Safari's windows change under it (a window that is opened or raised mid-enumeration moves another one back, which is then read at two positions); that state SHALL be refused too, with an error that says the windows changed while they were read and to run the command again. This is the one refusal that does not always fail the command, and the exception SHALL NOT be extended to other callers or to other refusals by resemblance: a caller that only lists the documents (`documents`, and the `documents` step of `exec`), and `open --new-window --profile P --allow-hid` before it presses the menu item, read the enumeration again after this refusal, as the document-listing requirement "The document list is read again when it changed during the read" states, and fail with this error only when the last read is refused the same way. After the press that command lists the windows until it has told the new one, as the page-visibility requirement "A new window in a profile is told by its id" says. Any other command that resolves a target reads the enumeration once, and this refusal fails it. No refused list returns a window to any caller. This check catches only a window whose id is read at two positions. The enumeration reads each window's id first and names the window by that id in every later read, so the name (and so the profile), current tab and tabs of a record with an id come from the window with that id (safari-browser#379). The record's position is the window's place when its id was read; a window raised after that leaves the positions stale, so a caller that acts on a position can reach another window. A window raised or opened while the list is read can also be read twice (caught by this check) or, when a window opened, leave the last window unread (not caught). A record without an id (Safari answered `missing value` for the id, or the id of a window with no tabs could not be read) is read by its position, so its fields, its name and profile included, can come from two windows. A window id that is a real number (osascript writes `3.5` or `5.36870912E+8`, the daemon conversion `«class doub»`; an id of 2^29 or more arrives as one) SHALL fail with an error that names the AppleScript integer limit as the likely cause and SHALL NOT suggest that running the command again helps; this applies to real numbers only, and SHALL NOT be extended to other kinds by resemblance. A window id that is any other non-integer kind (a boolean, raw data, a class, text or a list) is a shape problem. Every rejection other than these two SHALL say the list could not be read, to run the command again, and to report it if it keeps failing. A window with tabs whose current-tab index is above its tab count (a tab opened and made current between the two reads) SHALL be listed with all its tabs and no tab current; its current-tab index SHALL NOT be taken to be tab 1. `missing value` SHALL decode to an empty URL, title or window name and to no window id. The error's reason SHALL name only positions, counts and kinds of value, and SHALL NOT contain any text from the enumeration's strings or atoms.

#### Scenario: an empty text is not "no windows"

- **WHEN** the enumeration text is empty
- **THEN** the command fails with `windowEnumerationCorrupt` instead of reporting that Safari has no windows

#### Scenario: unequal URL and name lists

- **WHEN** a window's URL list has 3 items and its name list has 4
- **THEN** the command fails with `windowEnumerationCorrupt` whose reason names the window's position and the two counts and contains none of the names

##### Example: rejected shapes

| Enumeration text | Rejected because |
| --- | --- |
| `` | empty text |
| `{{1, 7, "w", 1, {"u"}, {"t"}, 9}}` | seven elements |
| `{{2, 7, "w", 1, {"u"}, {"t"}}}` | first window numbered 2 |
| `{{1, 3.5, "w", 1, {"u"}, {"t"}}}` | window id is a real number (the 2^29 advice, no rerun) |
| `{{1, true, "w", 1, {"u"}, {"t"}}}` | window id is a boolean (shape advice) |
| `{{1, 7, "w", 1, {}, {}}}` | no tabs but a current tab |
| `{{1, 7, "w", 1, {"u"}, {"t"}}, {2, 7, "x", 1, {"v"}, {"s"}}}` | duplicate window id |

#### Scenario: a tab opened during the enumeration

- **WHEN** a window's record has two tabs and current-tab index 3
- **THEN** the window is listed with both tabs, neither marked current
- **AND** `pdf` and `upload --native`, naming tab 1 with `--window-id` and `--tab-in-window 1`, switch to tab 1 instead of assuming it is current
- **AND** `close` naming that tab closes tab 1 by its position in the window and makes no tab current
- **AND** `screenshot` naming that tab refuses with `backgroundTabNotCapturable` (v2.9.0 captured the window, which showed the newly opened tab)
- **AND** document-scoped JavaScript commands, which do not read the window's current-tab index, behave as before

##### Example: close

- **GIVEN** window 101 with two tabs and current-tab index 3
- **WHEN** `close --window-id 101 --tab-in-window 1` runs
- **THEN** tab 1 is closed where it is, and no script changes the current tab

#### Scenario: a current-tab index below 1 on a window with tabs

- **WHEN** a window's record has two tabs and current-tab index 0
- **THEN** the command fails with `windowEnumerationCorrupt`

#### Scenario: the advice follows the reason

- **WHEN** the enumeration is rejected because two windows report one id
- **THEN** the error says the windows changed while they were read and to run the command again, without asking for a report
- **AND** when it is rejected because a window id is a real, the error names the AppleScript integer limit and does not suggest running the command again

##### Example: a tab opened during the enumeration, by command

Window id 5822 is listed with two tabs and current-tab index 3. Each command names tab 1 with `--window-id 5822 --tab-in-window 1`.

| Command | What it does with tab 1 |
| --- | --- |
| `pdf --allow-hid out.pdf` | the export script makes `tab 1 of window id 5822` current before it raises the window |
| `upload --native "input" f.txt` | one AppleScript makes `tab 1 of window id 5822` current |
| `close` | one AppleScript closes `tab 1 of window id 5822`; no tab is made current |
| `screenshot out.png` | refuses with `backgroundTabNotCapturable` |

---
### Requirement: Page text cannot forge enumeration rows

The rows and window ids the system derives from the enumeration SHALL depend only on the enumeration's structure, never on the characters inside tab titles, window names or URLs. The profile of a window is derived from its name and the title of its current tab (requirement "A title does not decide the profile"). This SHALL NOT change the keys or the row shape of `documents --json` (the key `visibility` on every row is of the capability `page-visibility`). The decoded title, URL and window name SHALL hold the characters Safari returned, and `--json` SHALL print them as they are, except that an unpaired UTF-16 surrogate SHALL be dropped together with the characters after it up to the next `"` or `\` in that string, identically on both execution paths (the rule of the requirement "Both execution paths produce the enumeration in AppleScript source form"). Safari cuts `name of tab` at 1000 UTF-16 units without regard to surrogate pairs, so a title ending in an emoji can arrive with an unpaired high surrogate; such a tab SHALL stay listed with its URL, and its window SHALL keep its window id.

#### Scenario: a title that holds a forged record

- **WHEN** the current tab of a window of a named profile, with three tabs, has a title holding U+001E, a record for tab 99 of window 1 with a URL on another host, and U+001E again
- **THEN** the enumeration yields exactly three tabs for that window, the decoded title holds those characters unchanged, and the window keeps its own profile and window id

##### Example: the row of documents --json

- **GIVEN** one tab whose title holds U+001E and a record for another tab
- **WHEN** the rows of `documents --json` are made
- **THEN** there is one row, with that title unchanged and the keys `blocking_dialog`, `index`, `is_current`, `profile`, `tab_in_window`, `title`, `url`, `visibility`, `window` and `window_id`

#### Scenario: a title cut inside a surrogate pair

- **WHEN** a window with id 4711 has two tabs, the second of which is current and has the title `a` × 999 followed by an unpaired U+D83D (Safari's 1000-unit cut through `😀`), and the window name is `個人 — ` followed by that title
- **THEN** on either execution path the enumeration lists both tabs, the second with its URL and the title `a` × 999
- **AND** both tabs carry window id 4711 and the profile `個人`
- **AND** `documents --json` lists two rows, `--url` with the second tab's URL selects it, and `--window-id 4711 --profile 個人` selects the window

#### Scenario: text-mode output is outside this requirement

- **WHEN** `documents` prints a title in text mode (`tabs` reads its titles with its own per-tab reads, not from this enumeration)
- **THEN** this requirement makes no claim about how control characters in it are shown; the document-listing requirement "List all Safari documents" and the tab-management requirement "List all tabs" say how text mode escapes them (#369)

---
### Requirement: A title does not decide the profile

Safari names a window of a named profile `<profile> — <title of its current tab>`. A window of the default profile has the title alone, or the name of that profile in front as well; which of the two Safari writes was not checked, and both are read right. The system SHALL take the title of the current tab off the end of the window name to find the profile, and SHALL compare Unicode scalars: a name that equals the title gives no profile, and a name that ends with ` — ` and the title gives what is in front of that, or no profile when nothing is. The name and the title are read one after the other. So the name and the number of the current tab SHALL be read before the titles, and again after them. When one of them changed (compared case-sensitively), the window SHALL be read again, with its tabs counted again, three times in all at most: the page changed its title, another tab came to the front, or the tabs were moved. Once the name, the number and the titles of one reading are there, they SHALL stay when a later read of the window fails, the second look at the name of that reading included, or when the window has no tab any more: it may be gone by then. An error before that fails the listing. When the window that is gone was not the last one in Safari's order, the windows behind it move up, and the read of the last position fails the listing: it SHALL NOT go on, because one of them would be left out. The name and the title can still fail to fit: the name changed in every reading, the window was gone before it could be read again, or Safari cut one of them. Then a title that holds ` — ` SHALL give no profile, because it could be all of the name, and for any other title, and for a window with no current tab, the profile SHALL be what is in front of the first ` — ` of the name.

What stays open is a name or a place that changes and changes back within one reading, a window that changed in all three readings or that changed and was gone, and a window without a current tab, whose name alone is read. A name of a profile that holds ` — ` itself is read whole when the name and the title fit, and is cut at its first ` — ` when they do not, or is no profile when the title holds ` — ` as well; `--profile` SHALL take it.

#### Scenario: A title does not decide the profile

- **WHEN** the windows are listed
- **THEN** a window has the profile that Safari put in front of the title, whatever the title is, when the two fit

##### Example: names and titles

| Window name | Title of the current tab | Profile |
| ----------- | ------------------------ | ------- |
| `Work — Inbox` | `Work — Inbox` | none |
| `Work — Inbox` | `Inbox` | `Work` |
| `Work — Project — Q1` | `Project — Q1` | `Work` |
| `Work — Home — x` | `Home — x` | `Work` |
| `Work — ` and a title that starts with U+0301 or U+20DD | that title | `Work` |
| `Work — ` | empty | `Work` |
| `Just a title` | `Just a title` | none |
| ` — x` | `x` | none |

##### Example: the name and the title do not fit

| Window name | Title of the current tab | Profile |
| ----------- | ------------------------ | ------- |
| `Work — (1) Inbox` | `Inbox` | `Work` |
| `Work — a` | `Work — b` | none |
| `Work — b` | `Work — ` and a text that starts with U+0301 | none |
| `Work — Inbox` | no tab is the current one, or no tab at all | `Work` |
| `No separator` | `y` | none |

##### Example: the title or the tab changes while it is read

| Name before | Titles, and the current one | Name after | Profile |
| ----------- | --------------------------- | ---------- | ------- |
| `Work — Inbox — Gmail` | `Gmail` | `Work — Gmail` | `Work` |
| `Work — Mail (1) — Inbox` | `Mail (2) — Inbox` | `Work — Mail (2) — Inbox` | `Work` |
| `Work — x` | `x` | `x` | none |
| `Work — a` | `Work — a` and `b`, the second | `b` | none |

- **WHEN** the names after stay as they are
- **THEN** the window is read a second time and has the profile of the last column

##### Example: the current tab is moved

- **GIVEN** the window `Work — Inbox — Gmail`, whose first tab, titled `Inbox — Gmail`, is the current one
- **WHEN** it is dragged behind a tab titled `Gmail` after its number was read and before the titles are
- **THEN** the window is read again, and its profile is `Work`, not `Work — Inbox`

##### Example: the window closes while it is read again

- **GIVEN** a window, the last one or the only one, whose name changed during the first reading
- **WHEN** it is gone at the second look at the name, at the start of the second reading or at its end, or has no tab any more
- **THEN** it is listed with the tabs, the titles and the profile of the last reading whose titles were read
- **AND** when it is gone before the titles of the first reading are read, the listing fails with Safari's error

##### Example: a window that is not the last one closes

- **GIVEN** two windows, and the name of the first one changed during its first reading
- **WHEN** the first one is gone at the second look at its name
- **THEN** the second one is at the first position then, the read of the second position fails, and the listing fails with Safari's error

##### Example: a profile with a dash in its name

- **GIVEN** the windows `R&D — Inbox` and `R&D — Lab — Inbox`, each with a page titled `Inbox` at an address that holds `page.example`
- **WHEN** a command is given `--url page.example --profile "R&D — Lab"`
- **THEN** it acts on the second window

##### Example: the window is not a candidate

- **GIVEN** a window of the default profile with a page titled `Work — Inbox`, and a window of the profile `Work` with a page titled `Inbox`, both at addresses that hold `page.example`
- **WHEN** a command is given `--url page.example --profile Work`
- **THEN** it acts on the second window

---
### Requirement: Decode plain enumeration strings directly

The parser SHALL decode unescaped strings from their original UTF-8 slice and preserve escaped-string and byte-offset semantics.

#### Scenario: Decode plain enumeration strings directly

- **WHEN** plain and escaped titles appear together in a list
- **THEN** all decoded strings and malformed escape offsets agree with the original grammar.

<!-- @trace
source: idd-648-plain-window-strings
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Utilities/AppleScriptSourceForm.swift
  - Tests/SafariBrowserTests/AppleScriptSourceFormTests.swift
-->
