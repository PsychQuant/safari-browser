## MODIFIED Requirements

### Requirement: Focus-existing for known URLs

When a command's purpose is to make a URL visible to the user (e.g., `open <url>`), and Safari already has a tab whose URL exactly matches the requested URL, the default behavior SHALL be to focus that existing tab rather than navigate the front tab or create a duplicate tab. With `--profile` and no targeting flag, only the tabs of that profile count (#360).

"Focus the existing tab" resolves to a specific action determined by the spatial interaction gradient defined below. The original "navigate front tab" behavior MAY be preserved through an explicit `--replace-tab` opt-in.

#### Scenario: Open URL that is already open

- **WHEN** Safari has a tab at `https://web.plaud.ai/` (not currently focused)
- **AND** user runs `safari-browser open https://web.plaud.ai/`
- **THEN** the system SHALL focus the existing tab rather than navigate the current tab or open a new duplicate tab
- **AND** focus resolution SHALL follow the spatial gradient (switch tab within window, or raise window in current Space, or, for a tab in another Space, what its layer 4 and the two exceptions to it say)

#### Scenario: --replace-tab preserves legacy behavior

- **WHEN** user runs `safari-browser open --replace-tab https://web.plaud.ai/` with the same state as above
- **THEN** the system SHALL navigate the current tab of the front window to `https://web.plaud.ai/` regardless of whether an existing tab matches
- **AND** SHALL NOT raise or focus any other tab
