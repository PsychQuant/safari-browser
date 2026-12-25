## MODIFIED Requirements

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
