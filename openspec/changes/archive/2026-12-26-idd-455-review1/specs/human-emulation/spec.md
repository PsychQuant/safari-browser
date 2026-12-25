## MODIFIED Requirements

### Requirement: Focus-existing for known URLs

When a command opens a URL (e.g., `open <url>`), and Safari already has a tab whose URL exactly matches the requested URL, the default behavior SHALL be to use that existing tab rather than navigate the front tab or create a duplicate tab. With `--profile` and no targeting flag, only the tabs of that profile count (#360).

Without `--foreground`, "use" means what the requirement "What the person is looking at stays" of `non-interference` says: the tab becomes the current one of a window that is not in front, and in the front window nothing is switched. With `--foreground` the tab is focused, by the action that the spatial interaction gradient defined below determines. The original "navigate front tab" behavior MAY be preserved through an explicit `--replace-tab` opt-in.

#### Scenario: Open URL that is already open

- **WHEN** Safari has a tab at `https://web.plaud.ai/` (not currently focused)
- **AND** user runs `safari-browser open https://web.plaud.ai/ --foreground`
- **THEN** the system SHALL focus the existing tab rather than navigate the current tab or open a new duplicate tab
- **AND** focus resolution SHALL follow the spatial gradient (switch tab within window, or raise window in current Space, or, for a tab in another Space, what its layer 4 and the exception to it say)

#### Scenario: --replace-tab preserves legacy behavior

- **WHEN** user runs `safari-browser open --replace-tab https://web.plaud.ai/` with the same state as above
- **THEN** the system SHALL navigate the current tab of the front window to `https://web.plaud.ai/` regardless of whether an existing tab matches
- **AND** SHALL NOT raise or focus any other tab

---
### Requirement: Spatial interaction gradient

When a command that was given `--foreground` must reveal a target tab that is not currently focused, it SHALL choose the action based on the spatial relationship between the invocation context and the target tab. The gradient has four layers, applied in order. This gradient is for a command that was given `--foreground`. Without the flag the requirement "What the person is looking at stays" of `non-interference` applies instead (#494).

1. **Target is front tab of front window** — bring Safari to the front; another app can cover it.
2. **Target is a background tab within the same window** — issue AppleScript `set current tab of window N to tab T` to switch tab within the window, and bring Safari to the front. `--foreground` asks for this.
3. **Target is in a different window within the same macOS Space** — activate that window (raise to front) and, if necessary, switch its current tab. This action is classified as passively interfering; an `stderr` warning SHALL be emitted.
4. **Target is in a window on a different macOS Space** — do NOT perform cross-Space raise. Instead, fall back to opening a new tab in the current Space's front window (or the inferred user-active window).

Layer 4 has one exception: the window in which the new tab would be made (the front window; with `--profile`, the front window of that profile, #360) is in another Space as well. A new tab would not be in this Space either, and only be a second one. So none SHALL be made: the tab that was found, that of this window before one of another, SHALL be made the current one of its window, the window and Safari SHALL NOT be raised, and stderr SHALL say in which window the page is and that it is in another Space. This comes before layers 1 and 2: they are for a front window that is not known to be in another Space. A tab that is the current one there already needs no script, and stderr says the same. When it is not known in which Space that window is, the new tab SHALL be made there, and stderr SHALL say that it could not tell.

Space membership SHALL be read from the window server: the Spaces of a window (`CGSCopySpacesForWindows`; one that is on all desktops has several) and the Space that each display shows (`CGSCopyManagedDisplaySpaces`). A window SHALL count as being in this Space when a display shows one of its Spaces. When the window server names no Space of the window, or not the one of every display, the system SHALL take the window for one in this Space (layer 3), and SHALL say on stderr that it could not tell when it raises it. Neither question needs a permission; the id of the window is read from the listing of Safari, or, when that gave none, with Accessibility, by the position of the window. A window that has an id SHALL NOT be asked for by its position, because another window can be there (#473).

#### Scenario: Same-window background tab switches without warning

- **WHEN** Safari's front window, which is not in another Space, has two tabs and the target is the background tab
- **AND** the command's semantics permit tab switching (e.g., `open --foreground`)
- **THEN** the system SHALL switch the current tab of that window to the target tab and bring Safari to the front
- **AND** SHALL NOT emit any stderr interference warning

#### Scenario: Cross-window same-Space raise emits warning

- **WHEN** `--foreground` is given, the target tab is in window 2 and window 1 is currently frontmost, and both windows are in the same Space
- **THEN** the system SHALL activate window 2 (raising it to front)
- **AND** SHALL switch window 2's current tab to the target tab if needed
- **AND** SHALL emit a stderr warning indicating the window was raised

#### Scenario: Cross-Space target falls back to new tab

- **WHEN** `--foreground` is given and the target tab exists in window 3 which is on a different macOS Space from the caller's current Space, and the front window is in the current Space
- **AND** the window server says in which Space the window is
- **THEN** the system SHALL NOT raise window 3 or switch Space
- **AND** SHALL open a new tab in the current Space's front window navigated to the requested URL
- **AND** SHALL emit a stderr note indicating the existing tab was left on another Space

#### Scenario: Space detection unavailable falls back to same-Space behavior

- **WHEN** the window server does not say in which Space the window is, or which Spaces the displays show
- **AND** a focus-existing operation with `--foreground` needs cross-Space classification
- **THEN** the system SHALL treat the target as same-Space (performing layer 3 raise) rather than guess
- **AND** SHALL emit a stderr note indicating Space detection was unavailable

##### Example: not known

| Shown | Spaces of the window | stderr |
| ----- | -------------------- | ------ |
| 7 | not known | the warning about the raised window, and that its Space could not be told |
| not known | 7 | the same |
| any | not known, and it is the front window | nothing about its Space, as no window is raised over another |

#### Scenario: The Space of a window is read

- **WHEN** `--foreground` is given and the page is open in a window that is not the front one
- **THEN** whether that window is in this Space SHALL be what the window server says

##### Example: a window on the screen

- **WHEN** the Spaces of the windows that are on the screen are asked for
- **THEN** the window server names one, on the macOS versions that this program supports; for a window that does not exist it names none

##### Example: two displays

| What the displays show | Counts as shown |
| ---------------------- | --------------- |
| Space 1 | 1 |
| Space 1, and Space 5 on the second | 1 and 5 |
| Space 1, and nothing known of the second | not known |

##### Example: which windows count as being here

| Shown | Spaces of the window | `open <url> --foreground` |
| ----- | -------------------- | ------------------------- |
| 7 and 8 | 8 | raises it |
| 7 | 1, 7 and 9 | raises it |
| 7 and 8 | 9, and the front window is in 7 | leaves it and makes a new tab in front |
| 7 and 8 | 9, and so is the front window | makes the tab the current one of its window, raises nothing and makes no tab |
| 7 and 8 | 9, and the Space of the front window is not known | leaves it, makes a new tab in front, and says that the Space of the front window could not be told |

##### Example: which window is asked for

| Id in the listing | What the window server says of that id | Spaces |
| ----------------- | ------------------------------------- | ------ |
| 42 | 7 | 7 |
| 42 | none | not known; its position is not asked |
| none | | those of the window at its position |
