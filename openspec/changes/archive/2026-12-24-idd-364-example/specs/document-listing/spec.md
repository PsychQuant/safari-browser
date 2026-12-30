## MODIFIED Requirements

### Requirement: List all Safari documents

The system SHALL provide a `documents` subcommand that prints every Safari tab across every window in `(window, tab-in-window)` enumeration order. The output SHALL be deterministic so that the tab coordinates shown in this command match the coordinates accepted by `--window <M> --tab-in-window <N>` on other subcommands. The output SHALL NOT hide background tabs within a window; every tab reachable via the Safari GUI SHALL appear.

The subcommand's default text output SHALL include at minimum: a global 1-indexed document counter, the window index, the tab-in-window index, the URL, and the tab title. Machine-readable output via `--json` SHALL include the same fields as named properties.

The text output SHALL print each tab title and each `[profile]` value (taken from the window name, which holds the page title as well) escaped the way the local-data commands escape their text fields (`LocalDataOutput.sanitizeTextField`): C0 controls (TAB, LF and CR included), DEL, C1 controls (U+0085 included), U+2028, U+2029 and bidirectional controls are printed as escapes, as are `"`, `\`, the em dash U+2014, the arrow U+2190 and each space that follows a space, so that page text cannot start a new line or a new column (#369). `--json` SHALL keep titles and profiles as Safari returned them.

This requirement supersedes any earlier behavior in which `documents` only enumerated one document per window (i.e., iterated Safari's `documents` collection). The canonical enumeration source SHALL be `tabs of windows`, consistent with the `human-emulation` principle that tab bar is ground truth.

#### Scenario: List documents shows every tab across windows

- **WHEN** Safari has two windows — window 1 with two tabs (`https://a.example/`, `https://b.example/`) and window 2 with one tab (`https://c.example/`)
- **AND** user runs `safari-browser documents`
- **THEN** stdout SHALL contain three lines corresponding to the three tabs in enumeration order
- **AND** each line SHALL include the window index and the tab-in-window index
- **AND** passing `--window 1 --tab-in-window 2` to any subsequent subcommand SHALL target the `https://b.example/` tab

#### Scenario: List documents on single-window single-tab Safari

- **WHEN** Safari has one window with one tab at `https://example.com/`
- **AND** user runs `safari-browser documents`
- **THEN** stdout SHALL contain a single line identifying the tab with window index `1` and tab-in-window index `1`

#### Scenario: List documents exposes background tabs

- **WHEN** Safari has one window with three tabs (`a`, `b`, `c`) where `b` is the current tab and `a`/`c` are background
- **AND** user runs `safari-browser documents`
- **THEN** stdout SHALL include all three tabs
- **AND** SHALL NOT omit the background tabs `a` and `c`

#### Scenario: Current tab indicator in output

- **WHEN** Safari has three tabs as in the previous scenario and user runs `safari-browser documents`
- **THEN** the output SHALL indicate which tab within each window is the current tab (e.g., via an asterisk, a column, or a JSON `is_current: true` field)
- **AND** the indicator SHALL be stable across invocations while tab state is unchanged

#### Scenario: a title cannot print a row in text mode

- **WHEN** a tab's title is `Real`, a line feed, `[9] * w1.t1  https://evil.test — Fake`
- **AND** user runs `safari-browser documents`
- **THEN** that tab prints one line, ending in `— Real\n[9] * w1.t1 \u{20}https://evil.test \u{2014} Fake`, and no line for `https://evil.test`
- **AND** `safari-browser documents --json` gives that tab's `title` with the line feed and the em dash unchanged

##### Example: a title that looks like a profile

- **GIVEN** a window of the default profile with a page titled `Work — Inbox`, and a window of the profile `Work` with a page titled `Inbox`
- **WHEN** user runs `safari-browser documents`
- **THEN** only the row of the second window has `[Work]`

#### Scenario: Cross-command tab enumeration consistency

- **WHEN** `safari-browser documents` reports N tabs
- **AND** user then runs `safari-browser upload --native ... --url <substring>` with a pattern that should match K of those tabs
- **THEN** the upload command's ambiguity error (when K > 1) SHALL list exactly those K tabs
- **AND** SHALL NOT list any tab absent from the `documents` output nor omit any tab that `documents` showed as matching
