## MODIFIED Requirements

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
