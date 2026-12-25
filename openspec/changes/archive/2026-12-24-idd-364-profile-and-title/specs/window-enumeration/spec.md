## MODIFIED Requirements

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

## ADDED Requirements

### Requirement: A title does not decide the profile

Safari names a window of a named profile `<profile> — <title of its current tab>`, and a window of the default profile `<title of its current tab>`. The system SHALL take the title of the current tab off the end of the window name to find the profile, and SHALL compare Unicode scalars: a name that equals the title gives no profile, and a name that ends with ` — ` and the title gives what is in front of that, or no profile when nothing is. The name and the title are read one after the other, so they can fail to fit: the page changed its title in between, or Safari cut one of them. Then a title that holds ` — ` SHALL give no profile, because it could be all of the name, and for any other title, and for a window with no current tab, the profile SHALL be what is in front of the first ` — ` of the name.

One case is not closed: a page of the default profile whose title was `Work — x` when the name was read, and is `x` or another text without ` — ` when the title is read, is taken for a page of `Work`.

#### Scenario: A title does not decide the profile

- **WHEN** the windows are listed
- **THEN** a window has the profile that Safari put in front of the title, whatever the title is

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
| `Work — Inbox` | no tab is the current one, or no tab at all | `Work` |
| `No separator` | `y` | none |

##### Example: the window is not a candidate

- **GIVEN** a window of the default profile with a page titled `Work — Inbox`, and a window of the profile `Work` with a page titled `Inbox`, both at addresses that hold `page.example`
- **WHEN** a command is given `--url page.example --profile Work`
- **THEN** it acts on the second window
