## MODIFIED Requirements

### Requirement: Screenshot command accepts full TargetOptions

The `screenshot` command SHALL accept every targeting flag of `TargetOptions`: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window` and `--window-id` (each with or without `--tab-in-window`), `--tab`, `--document`, and `--profile`. When any of them is given, `--profile` alone included, the system SHALL resolve the target to a physical window index via the native path resolver before anything is captured, and a target that is not found or is ambiguous SHALL fail the command. `--profile` alone names the profile's first window. The subsequent capture behavior depends on whether the system has Accessibility permission, per the Hidden window capture requirement below.

The `screenshot` command SHALL NOT reject `--url`, `--tab`, or `--document` at validation time. A target that resolves to a tab that is not its window's current tab SHALL be refused.

The steps that read or scroll the page (`--full`, `--element`) SHALL address the target of that one resolution, so `--first-match` applies to them and warns once. For a target that names a tab, each step SHALL run only while the current tab of that window is still the one at the resolved position; for a target that names only a window, each step addresses the tab that is current in that window. A step before the capture, or the measurement of the element to crop to, that finds another position current SHALL fail the command; putting the scroll position back afterwards is best effort and does not. When the listing carried no window id, the steps address the resolved position instead and that check is not made.

The check and the step are separate Apple events, so a tab switch that lands between them is not detected. The check compares positions: Safari gives a tab no stable identity, so a tab that took the position of a closed one is not told apart. The URL of the tab is not checked again: a tab that navigates after the resolution is captured and measured as it is by then. The capture itself is of the window, whichever tab it shows at that moment.

#### Scenario: screenshot --url resolves target window

- **WHEN** Safari has two windows, one showing `https://web.plaud.ai/`
- **AND** user runs `safari-browser screenshot --url plaud /tmp/plaud.png`
- **THEN** the system SHALL resolve `--url plaud` to the plaud window index
- **AND** SHALL capture that window's content
- **AND** SHALL save the PNG to `/tmp/plaud.png`

#### Scenario: screenshot --document maps to owning window

- **WHEN** Safari has three documents across two windows
- **AND** user runs `safari-browser screenshot --document 3 /tmp/third.png`
- **THEN** the system SHALL identify which window owns the third document
- **AND** SHALL capture that window's content

#### Scenario: Each targeting flag picks the window that is captured

- **WHEN** Safari's window 1 (id 101) shows `https://w1.example/1`, its window 2 (id 102) shows `https://w2.example/1`, each has two more tabs, and both belong to the profile `個人`
- **THEN** the window resolved for the capture is the one in the table

##### Example: flags and windows

| Flags | Window |
| ----- | ------ |
| `--url w2.example/1` | 2 |
| `--url-exact https://w2.example/1` | 2 |
| `--url-endswith w2.example/1` | 2 |
| `--url-regex w2\.example/1$` | 2 |
| `--window-id 102` | 2 |
| `--document 4` | 2 |
| `--profile 個人` | 1 |
| `--profile 其他` | none: document not found |
| `--url-exact https://w2.example/2` | none: a background tab is refused |
| (no flag) | none: no target is resolved |

#### Scenario: Page steps read the tab that was captured

- **WHEN** a URL pattern matches several tabs and `--first-match` is given
- **THEN** the page steps address the tab the capture was resolved to, without listing the tabs again

##### Example: ambiguous URL with --first-match

- **GIVEN** the pattern `w1.example` matches three tabs of window id 101, the first being its current tab
- **WHEN** the target of `screenshot --full --url w1.example --first-match` is resolved and a script is sent to it, as the page steps do
- **THEN** the script addresses tab 1 of window id 101, the tabs were listed once, and one warning was printed by both together

#### Scenario: A listing without window ids

- **WHEN** the listing of the windows carries no id for the window that a flag names
- **THEN** the page steps address the position that was resolved

##### Example: the page steps go to the captured window

- **GIVEN** two windows whose ids could not be read, window 1 with `https://w1.example/1` and window 2 with `https://w2.example/1`
- **WHEN** `screenshot --full --url w2.example/1` runs
- **THEN** window 2 is captured, and the page steps go to window 2 by its position
