## MODIFIED Requirements

### Requirement: A title does not decide the profile

Safari names a window of a named profile `<profile> — <title of its current tab>`. A window of the default profile has the title alone, or the name of that profile in front as well; which of the two Safari writes was not checked, and both are read right. The system SHALL take the title of the current tab off the end of the window name to find the profile, and SHALL compare Unicode scalars: a name that equals the title gives no profile, and a name that ends with ` — ` and the title gives what is in front of that, or no profile when nothing is. The name and the title are read one after the other. So the name SHALL be read before the number of the current tab and the titles, and again after them, and when it changed, the window SHALL be read again, with its tabs counted again, at most three times in all: the page changed its title, or another tab came to the front. When the window is gone by then, what was read SHALL stay. The name and the title can still fail to fit: the name changed in every reading, or Safari cut one of them. Then a title that holds ` — ` SHALL give no profile, because it could be all of the name, and for any other title, and for a window with no current tab, the profile SHALL be what is in front of the first ` — ` of the name.

What stays open is a name that changes and changes back within one reading, a window whose name changed in all three readings, and a window without a current tab, whose name alone is read. A name of a profile that holds ` — ` itself is read whole, and `--profile` SHALL take it.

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

##### Example: a profile with a dash in its name

- **GIVEN** the windows `R&D — Inbox` and `R&D — Lab — Inbox`, each with a page titled `Inbox` at an address that holds `page.example`
- **WHEN** a command is given `--url page.example --profile "R&D — Lab"`
- **THEN** it acts on the second window

##### Example: the window is not a candidate

- **GIVEN** a window of the default profile with a page titled `Work — Inbox`, and a window of the profile `Work` with a page titled `Inbox`, both at addresses that hold `page.example`
- **WHEN** a command is given `--url page.example --profile Work`
- **THEN** it acts on the second window
