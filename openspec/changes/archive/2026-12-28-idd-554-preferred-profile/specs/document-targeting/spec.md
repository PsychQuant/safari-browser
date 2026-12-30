## MODIFIED Requirements

### Requirement: Backward compatibility with existing scripts

The system SHALL NOT change behavior for invocations that omit all target flags, beyond switching the default read-only query from `current tab of front window` to `document 1`. In single-window Safari usage, `document 1` MUST be equivalent to `current tab of front window`, so existing scripts that assume the legacy target SHALL continue to work without modification. The exception is a command that changes a page and runs after `open` or `tab new` put a page behind the one in front: it names no tab and fails, because it would act on the page of the person (non-interference, "What the person is looking at stays", #494). A command that only reads still runs there, but it reads the page in front and not the one that was opened, and says so on stderr. A person who sets a preferred profile asks for another change (capability `preferred-profile`, #554): a command without `--profile` then acts as if it had been given that one. When invocations supply `--url`, `--window`, `--tab`, or `--document`, window-scoped and keystroke-based operations SHALL use the native path resolver to map the target to a window index. The keystroke-based ones (`pdf`, and `upload` with `--native` or `--allow-hid`) SHALL then perform the raise / tab-switch / keystroke sequence on that resolved window; `close` and `screenshot` SHALL act on it where it is.

#### Scenario: Single-window default targeting matches legacy

- **WHEN** Safari has exactly one window with one tab
- **AND** user runs `safari-browser get url` without any target flag
- **THEN** the returned URL MUST equal the URL of `current tab of front window`

#### Scenario: Keystroke operations preserve front-window semantics when no flag given

- **WHEN** user runs `safari-browser upload --native <input> <file>` without any target flag
- **THEN** keystroke-driven operations SHALL continue to target `front window`
- **AND** SHALL NOT be redirected to a non-focused document

#### Scenario: Keystroke operations resolve target when flag given

- **WHEN** user runs `safari-browser upload --native <input> <file> --url plaud` and Safari has a plaud window that is not the front window
- **THEN** the system SHALL resolve the plaud window index
- **AND** SHALL raise that window (switching tab if the plaud document is in a background tab of that window)
- **AND** SHALL dispatch the keystroke path against the resolved, now-frontmost plaud window

##### Example: close sends no keys

- **GIVEN** window 101 in front, and window 202 behind it
- **WHEN** `close` names the second tab of window 101 or the current tab of window 202
- **THEN** that tab is closed, and no script activates Safari, raises a window or changes a current tab
