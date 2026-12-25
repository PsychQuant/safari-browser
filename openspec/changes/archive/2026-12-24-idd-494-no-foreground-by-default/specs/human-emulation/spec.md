## MODIFIED Requirements

### Requirement: Principle declaration

safari-browser default behaviors SHALL emulate how a human uses Safari through its GUI. When a design decision must choose between an implementation-convenient behavior and a human-intuitive behavior, the default SHALL favor the human-intuitive behavior. Alternative behaviors MAY be exposed through explicit opt-in flags (e.g., `--replace-tab`, `--first-match`, `--foreground`).

The `non-interference` principle comes first: when the two conflict, a command SHALL leave what the person is looking at alone, and what a person would have done in Safari's windows SHALL need a flag such as `--foreground` (#494). With that flag the spatial gradient defined in this specification says how.

#### Scenario: Default command behavior follows human intuition

- **WHEN** a developer adds a new safari-browser subcommand that takes a URL or a tab reference
- **THEN** the default behavior SHALL match what a human would expect after performing the equivalent action through Safari's GUI
- **AND** any implementation-level deviation from that behavior SHALL be exposed through a named opt-in flag rather than altering the default

#### Scenario: Cross-principle conflict leaves the front window alone

- **WHEN** a command's design would force a conflict between human-emulation (e.g., focus an existing tab) and non-interference (e.g., avoid raising a window)
- **THEN** the command's specification SHALL follow non-interference by default, and the spatial gradient of the requirement "Spatial interaction gradient" when `--foreground` is given

### Requirement: Focus-existing for known URLs

When a command opens a URL (e.g., `open <url>`), and Safari already has a tab whose URL exactly matches the requested URL, the default behavior SHALL be to use that existing tab rather than navigate the front tab or create a duplicate tab. With `--profile` and no targeting flag, only the tabs of that profile count (#360).

Without `--foreground`, "use" means what the requirement "What the person is looking at stays" of `non-interference` says: the tab becomes the current one of a window that is not in front, and in the front window nothing is switched. With `--foreground` the tab is focused, by the action that the spatial interaction gradient defined below determines. The original "navigate front tab" behavior MAY be preserved through an explicit `--replace-tab` opt-in.

#### Scenario: Open URL that is already open

- **WHEN** Safari has a tab at `https://web.plaud.ai/` (not currently focused)
- **AND** user runs `safari-browser open https://web.plaud.ai/ --foreground`
- **THEN** the system SHALL focus the existing tab rather than navigate the current tab or open a new duplicate tab
- **AND** focus resolution SHALL follow the spatial gradient (switch tab within window, or raise window in current Space, or, for a tab in another Space, what its layer 4 and the two exceptions to it say)

#### Scenario: --replace-tab preserves legacy behavior

- **WHEN** user runs `safari-browser open --replace-tab https://web.plaud.ai/` with the same state as above
- **THEN** the system SHALL navigate the current tab of the front window to `https://web.plaud.ai/` regardless of whether an existing tab matches
- **AND** SHALL NOT raise or focus any other tab

### Requirement: Spatial interaction gradient

When a command that was given `--foreground` must reveal a target tab that is not currently focused, it SHALL choose the action based on the spatial relationship between the invocation context and the target tab. The gradient has four layers, applied in order. This gradient is for a command that was given `--foreground`. Without the flag the requirement "What the person is looking at stays" of `non-interference` applies instead (#494).

1. **Target is front tab of front window** — no action; the tab is already visible.
2. **Target is a background tab within the same window** — issue AppleScript `set current tab of window N to tab T` to switch tab within the window. This action is classified as passively interfering and transitively authorized under the command's existing semantics (no new opt-in flag required).
3. **Target is in a different window within the same macOS Space** — activate that window (raise to front) and, if necessary, switch its current tab. This action is classified as passively interfering; an `stderr` warning SHALL be emitted.
4. **Target is in a window on a different macOS Space** — do NOT perform cross-Space raise. Instead, fall back to opening a new tab in the current Space's front window (or the inferred user-active window).

Layer 4 has two exceptions. A match in the window in which the new tab would be made (the front window; with `--profile`, the front window of that profile) is not left alone: when it is in another Space, its tab SHALL be made the current one there, because a new tab would only be a second one next to it, the window and Safari SHALL NOT be raised, and stderr SHALL say so. This comes before layers 1 and 2: they are for a front window that is not known to be in another Space. A tab that is the current one there already needs no script, and stderr says the same. With `--profile` the new tab of layer 4 is made in the front window of that profile, wherever it is (#360).

Space membership SHALL be detected via CGWindow API (`kCGWindowWorkspace` or equivalent). If the required permissions are not granted, the system SHALL fallback to the same-Space behavior (layer 3) rather than introduce unauthorized interference, and SHALL emit a stderr note indicating Space detection was unavailable.

#### Scenario: Same-window background tab switches without warning

- **WHEN** Safari's front window, which is not in another Space, has two tabs and the target is the background tab
- **AND** the command's semantics permit tab switching (e.g., `open --foreground`)
- **THEN** the system SHALL switch the current tab of that window to the target tab
- **AND** SHALL NOT emit any stderr interference warning

#### Scenario: Cross-window same-Space raise emits warning

- **WHEN** `--foreground` is given, the target tab is in window 2 and window 1 is currently frontmost, and both windows are in the same Space
- **THEN** the system SHALL activate window 2 (raising it to front)
- **AND** SHALL switch window 2's current tab to the target tab if needed
- **AND** SHALL emit a stderr warning indicating the window was raised

#### Scenario: Cross-Space target falls back to new tab

- **WHEN** `--foreground` is given and the target tab exists in window 3 which is on a different macOS Space from the caller's current Space
- **AND** Space detection succeeds via CGWindow API
- **THEN** the system SHALL NOT raise window 3 or switch Space
- **AND** SHALL open a new tab in the current Space's front window navigated to the requested URL
- **AND** SHALL emit a stderr note indicating the existing tab was left on another Space

#### Scenario: Space detection unavailable falls back to same-Space behavior

- **WHEN** CGWindow API denies access (screen recording permission not granted)
- **AND** a focus-existing operation with `--foreground` needs cross-Space classification
- **THEN** the system SHALL treat the target as same-Space (performing layer 3 raise) rather than guess
- **AND** SHALL emit a stderr note indicating Space detection was unavailable
