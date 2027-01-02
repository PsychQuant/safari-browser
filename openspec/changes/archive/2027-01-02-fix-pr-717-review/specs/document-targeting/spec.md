## MODIFIED Requirements

### Requirement: A large JavaScript result under a profile resolves a positional target once

A JavaScript result too large for one answer is stored in the page and read back by one call of the bridge (`doJavaScriptLarge`, which `snapshot` falls back to) over several round trips: the store first, then the reads of the chunks. Depending on the answers and on whose slot it is, the call also reads the length, reads the progress of the stored code, and removes the slot with a script of its own. When the bridge is called with a profile and a target that is still a position (the front window, window N, or tab M of window N), it SHALL resolve the target within the profile once, before the store, and SHALL give every round trip of the call that resolution: the window's id when the enumeration record carries one, and Safari's own window number when it carries none. The resolution has applied the profile, so the store SHALL NOT be given the profile again: given it, a number that is already Safari's own would be counted within the profile a second time. A target that already names a window by its id is not resolved here, and the store is given the profile with it; `--window-id`, a resolved tab, and a `--window N` whose id was read at command start (#354) arrive that way. Without a profile a positional target is passed on as it is, and no enumeration is read to resolve it.

With a window id, every round trip addresses the window the result was stored in, and a miss that a round trip after the resolution reports names `window id W`, not the `--window N` that was typed (a failure to remove the slot is not reported). Without one (the record carried no id) the resolution is a position, not a window: each round trip looks that position up again, so a window raised during the call can move the later round trips to another window, and a miss that a round trip reports names Safari's own window number and lists every profile's tabs (the exception named in the requirement "Document not found surfaces discoverable error").

A window-level target (the front window, or window N) is resolved to a window, not to a tab: each round trip reads the tab that is current in that window at that moment, as it does without a profile.

`snapshot` makes its first read with one call of its own and calls this read, with the same target, only when that answer is empty or is not a JSON object or array. With a profile, when that target is still a position, the two calls resolve it separately, each within the profile: the second can fail in a resolution of its own after the first call succeeded, and that failure is the resolver's `documentNotFound`, not a miss of a read.

#### Scenario: a window number under a profile

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and Safari's front window belongs to another profile
- **AND** the bridge's large read is called with window 2 as a position and the profile `Work` (a `--window 2 --profile Work` whose window id could not be read at command start)
- **THEN** the store, every chunk read, and the length read and the cleanup when they are sent, address window id 404
- **AND** the windows are listed once for the call

#### Scenario: a profile with no other target flag

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and Safari's front window belongs to another profile
- **AND** the bridge's large read is called with the front window and the profile `Work` (`--profile Work` and no other target flag)
- **THEN** every round trip addresses window id 303, and none addresses Safari's front window

#### Scenario: an enumeration record without a window id

- **WHEN** the enumeration carries no window ids and the first window of the profile `Work` is Safari's window 2
- **AND** the bridge's large read is called with window 1 as a position and the profile `Work`, and no window is raised during the call
- **THEN** every round trip addresses Safari's window 2
- **AND** the store does not take that 2 for the second window of `Work`

#### Scenario: without a profile

- **WHEN** the bridge's large read is called with window 2 as a position and no profile, and the read succeeds
- **THEN** every round trip addresses Safari's window 2, and no enumeration is read
