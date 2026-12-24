## MODIFIED Requirements

### Requirement: Hidden window capture via Accessibility bounds does not raise

When the system has Accessibility permission (`AXIsProcessTrusted()` returns true) and the user supplies a targeting flag that resolves to a window that is not currently frontmost, the screenshot command SHALL find that window among the Accessibility windows by its bounds, and by its name too when more than one window has those bounds, read its window number (`_AXUIElementGetWindow`), and capture it by that number (`screencapture -x -l <number>`) WITHOUT raising the window to the front. A capture by number shows the window itself, not what lies over it; `screencapture` includes windows that are attached to it, such as a sheet. Whether macOS gives the picture of a minimized window, or of a window on another Space, was not tried and is not promised.

When Accessibility permission is NOT granted, a screenshot with a targeting flag that finds its tab or window SHALL fail with `accessibilityNotGranted`, whose message names the targeting flags and says how to grant the permission, and SHALL capture nothing: without Accessibility the window cannot be told from another one. A target that is not found, is ambiguous or is a background tab fails with its own error first, except a `--window N` that does not exist, given without `--profile` and `--tab-in-window`: there the permission is looked at first. `--element` and `--content-only` need the permission with and without a targeting flag; without it they SHALL fail with `accessibilityRequired`, which names the flag, before a window is looked for. Any other screenshot without a targeting flag needs no Accessibility permission: it finds the front window by its Core Graphics name.

#### Scenario: Screenshot captures background window without raising

- **WHEN** Safari has two windows, window 1 (focused) showing `https://github.com/` and window 2 (background) showing `https://web.plaud.ai/`
- **AND** Accessibility permission is granted
- **AND** user runs `safari-browser screenshot --url plaud /tmp/plaud.png`
- **THEN** the system SHALL capture window 2's content into `/tmp/plaud.png`
- **AND** window 1 SHALL remain the frontmost window
- **AND** window 2 SHALL NOT be raised or brought to the active Space

##### Example: how the window is captured

- **GIVEN** a window that was found and has the window number 4242
- **WHEN** it is captured into `/tmp/plaud.png`
- **THEN** `screencapture` gets `-x -l 4242 /tmp/plaud.png`, and no rectangle

#### Scenario: A targeted screenshot without Accessibility fails

- **WHEN** Accessibility permission is NOT granted
- **AND** user runs `safari-browser screenshot --url plaud /tmp/plaud.png`
- **THEN** the command SHALL fail with `accessibilityNotGranted`, and the message SHALL say how to grant the permission
- **AND** no file SHALL be written

#### Scenario: A window name cannot change which same-bounds window is captured

- **WHEN** two Safari windows have identical bounds, their Accessibility titles are `Bank` and `Bank` followed by U+001F and `evil`, and the target resolves to the second window
- **THEN** the system SHALL compare the second window's name as AppleScript reported it, cut at no character, with the Accessibility titles, and SHALL capture the second window
- **AND** the window's bounds and name SHALL be read as an AppleScript list in source form, so that no character in the name separates fields
- **AND** when the name equals no Accessibility title, or more than one, among the windows with those bounds, the system SHALL fail with `windowIdentityAmbiguous` and capture nothing
