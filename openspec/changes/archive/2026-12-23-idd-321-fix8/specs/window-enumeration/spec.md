## MODIFIED Requirements

### Requirement: Page text cannot forge enumeration rows

The rows and window ids the system derives from the enumeration SHALL depend only on the enumeration's structure, never on the characters inside tab titles, window names or URLs. Profiles are the exception this requirement does not close: a window's profile is parsed from its window name, which carries the page title. A default-profile window's name is its page title, so a title can claim a profile; and in a named-profile window, a title that starts with a combining mark (U+0301, for example) merges with the space that ends the ` — ` separator, so the separator after the profile name is not found, the profile is read up to a later ` — ` in the title or is none, and the window leaves its own profile. Both are tracked in #364. This SHALL NOT change the keys or the row shape of `documents --json` (the key `visibility` on every row is of the capability `page-visibility`). The decoded title, URL and window name SHALL hold the characters Safari returned, and `--json` SHALL print them as they are, except that an unpaired UTF-16 surrogate SHALL be dropped together with the characters after it up to the next `"` or `\` in that string, identically on both execution paths (the rule of the requirement "Both execution paths produce the enumeration in AppleScript source form"). Safari cuts `name of tab` at 1000 UTF-16 units without regard to surrogate pairs, so a title ending in an emoji can arrive with an unpaired high surrogate; such a tab SHALL stay listed with its URL, and its window SHALL keep its window id.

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
