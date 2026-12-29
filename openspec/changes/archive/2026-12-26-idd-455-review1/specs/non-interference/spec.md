## MODIFIED Requirements

### Requirement: Spatial interference gradient for focus-existing

When a command that was given `--foreground` (such as `open <url> --foreground`) needs to reveal an existing Safari tab that is not currently focused, the system SHALL classify the interference level based on the spatial relationship between the target tab and the currently frontmost Safari context. The classification SHALL map to concrete behavior according to the following gradient. This gradient is for a command that was given `--foreground`. Without the flag the requirement "What the person is looking at stays" of `non-interference` applies instead (#494).

| Spatial layer | Condition | Behavior | Interference classification |
|---------------|-----------|----------|----------------------------|
| 1. Already focused | Target is the current tab of the front window | Bring Safari to the front; another app can cover it | Asked for by `--foreground` |
| 2. Same window | Target is a background tab within the front window | `set current tab of window N to tab T`, then bring Safari to the front | Asked for by `--foreground` |
| 3. Same Space | Target is in a different window sharing the caller's current macOS Space | Activate that window and, if needed, switch its current tab | Passively interfering; stderr warning SHALL be emitted |
| 4. Cross-Space | Target is in a window on a different macOS Space | Do NOT raise across Space; fall back to opening a new tab in the current Space | Non-interfering (the cross-Space target is left undisturbed) |

Which Space a window is in, and what follows when that is not known, SHALL be as the requirement "Spatial interaction gradient" of `human-emulation` says (#473).

Layer 4 has one exception: the window in which the new tab would be made (the front window; with `--profile`, the front window of that profile, #360) is in another Space as well. A new tab would not be in this Space either, and only be a second one. So none SHALL be made: the tab that was found, that of this window before one of another, SHALL be made the current one of its window, the window and Safari SHALL NOT be raised, and stderr SHALL say in which window the page is and that it is in another Space. This comes before layers 1 and 2: they are for a front window that is not known to be in another Space. A tab that is the current one there already needs no script, and stderr says the same. When it is not known in which Space that window is, the new tab SHALL be made there, and stderr SHALL say that it could not tell.

This gradient SHALL apply uniformly to every command that performs focus-existing, not only `open`.

#### Scenario: Layer 1 — target already focused brings Safari forward

- **WHEN** user runs `safari-browser open https://example.com/ --foreground` and the front window, which is not in another Space, has its current tab at `https://example.com/`
- **THEN** the system SHALL NOT navigate or make a tab, and SHALL bring Safari to the front
- **AND** stderr SHALL contain no interference warning

#### Scenario: Layer 2 — same-window tab switch is silent

- **WHEN** user runs `safari-browser open https://b.example/ --foreground` and the front window, which is not in another Space, has two tabs (`a.example` current, `b.example` background)
- **THEN** the system SHALL switch the front window's current tab to the `b.example` tab and bring Safari to the front
- **AND** SHALL NOT emit a stderr interference warning

#### Scenario: Layer 3 — cross-window raise emits stderr warning

- **WHEN** `--foreground` is given, the target tab exists in window 2 and window 1 is currently frontmost, both in the same Space
- **THEN** the system SHALL activate window 2 (bringing it to front)
- **AND** SHALL switch window 2's current tab to the target tab if the target is not already current within window 2
- **AND** stderr SHALL contain a warning mentioning that a background window was raised

#### Scenario: Layer 4 — cross-Space target triggers new-tab fallback

- **WHEN** `--foreground` is given and the target tab exists in window 3 which is on macOS Space B
- **AND** the caller's current context and the front window are on Space A
- **AND** the window server reports that the window is on Space B
- **THEN** the system SHALL NOT raise window 3 or switch Space
- **AND** SHALL open a new tab in the front window of Space A navigated to the target URL
- **AND** stderr SHALL contain a note indicating an existing tab exists on another Space and was left undisturbed

#### Scenario: Space detection failure falls back to layer 3

- **WHEN** the window server does not say in which Space the window is
- **AND** a focus-existing operation needs to classify a cross-window target
- **THEN** the system SHALL proceed as if the target is in the same Space (layer 3: raise window)
- **AND** stderr SHALL contain a note indicating Space detection was unavailable. No permission would change that, so it names none

#### Scenario: Gradient applies to any focus-existing invocation

- **WHEN** a future command beyond `open` invokes focus-existing semantics with `--foreground` (e.g., a hypothetical `focus` subcommand)
- **THEN** its interference classification SHALL follow the same spatial gradient defined here
- **AND** SHALL NOT redefine the gradient behavior locally
