## MODIFIED Requirements

### Requirement: Tab auto-switch before keystroke dispatch

When the resolver determines that a target document resides in a non-current tab of its owning window, the system SHALL switch that window's active tab to the target before dispatching any keystroke. The tab switch SHALL use AppleScript `set current tab of window N to tab T`. The tab switch SHALL be classified as a passively interfering side effect transitively authorized by the `--native` or `--allow-hid` opt-in flag.

**Concurrent modification window** (#26 verify P1-3): The native-path workflow spans multiple independent `osascript` sessions — `listAllWindows` (resolver enumeration), `performTabSwitchIfNeeded` (optional tab switch), `getCurrentURL` / `ensureSystemEventsLive` (preflight), and the main upload / PDF keystroke dispatch. Safari window state MAY change between sessions (user closes a window, another AppleScript client reorders tabs); when the target window or tab disappears mid-workflow, downstream AppleScript surfaces the resulting runtime error rather than the user-friendly `documentNotFound` translation. Callers that cannot tolerate this race SHALL snapshot Safari state before invocation and validate it afterward; future hardening MAY consolidate the sessions behind a single `osascript` to close the gap.

#### Scenario: Target URL in background tab of a window

- **WHEN** Safari window 1 has three tabs: `https://github.com/` (current), `https://web.plaud.ai/` (background), `https://news.ycombinator.com/` (background)
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL switch window 1's current tab to the plaud tab
- **AND** SHALL raise window 1 to the front
- **AND** SHALL dispatch the keystroke path against the now-active plaud tab

#### Scenario: Target URL already in current tab

- **WHEN** Safari window 1's current tab is already `https://web.plaud.ai/`
- **AND** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud`
- **THEN** the system SHALL NOT issue a tab switch AppleScript command
- **AND** SHALL proceed directly to raise and keystroke
