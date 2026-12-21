## RENAMED Requirements

FROM: ### Requirement: A large JavaScript result under a profile is read from the window it was stored in
TO: ### Requirement: A large JavaScript result under a profile resolves a positional target once

## MODIFIED Requirements

### Requirement: A large JavaScript result under a profile resolves a positional target once

A JavaScript result too large for one answer is stored in the page and read back by one call of the bridge (`doJavaScriptLarge`, which `snapshot` falls back to) over several round trips: the store first, then a read of the length and the reads of the chunks. Depending on the answers and on whose slot it is, the call also reads the progress of the stored code and removes the slot. When the bridge is called with a profile and a target that is still a position (the front window, window N, or tab M of window N), it SHALL resolve the target within the profile once, before the store, and SHALL give every round trip of the call that resolution: the window's id when the enumeration record carries one, and Safari's own window number when it carries none. The resolution has applied the profile, so the store SHALL NOT be given the profile again: given it, a number that is already Safari's own would be counted within the profile a second time. A target that already names a window by its id is not resolved here, and the store is given the profile with it; `--window-id`, a resolved tab, and a `--window N` whose id was read at command start (#354) arrive that way. Without a profile a positional target is passed on as it is, and no enumeration is read to resolve it.

With a window id, every round trip addresses the window the result was stored in, and a miss that a round trip after the resolution reports names `window id W`, not the `--window N` that was typed (a failure to remove the slot is not reported). Without one (the record carried no id) the resolution is a position, not a window: each round trip looks that position up again, so a window raised during the call can move the later round trips to another window, and a miss that a round trip reports names Safari's own window number and lists every profile's tabs (the exception named in the requirement "Document not found surfaces discoverable error").

A window-level target (the front window, or window N) is resolved to a window, not to a tab: each round trip reads the tab that is current in that window at that moment, as it does without a profile.

`snapshot` makes its first read with one call of its own and calls this read, with the same target, only when that answer is empty or is not a JSON object or array. With a profile, when that target is still a position, the two calls resolve it separately, each within the profile: the second can fail in a resolution of its own after the first call succeeded, and that failure is the resolver's `documentNotFound`, not a miss of a read.

#### Scenario: a window number under a profile

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and Safari's front window belongs to another profile
- **AND** the bridge's large read is called with window 2 as a position and the profile `Work` (a `--window 2 --profile Work` whose window id could not be read at command start)
- **THEN** the store, the length read, every chunk read and the cleanup address window id 404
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

### Requirement: Document not found surfaces discoverable error

When the user supplies a target flag that does not match any document (URL substring not found, window index out of range, document index out of range), the system SHALL throw `SafariBrowserError.documentNotFound(pattern: String, availableDocuments: [String])`. The error description MUST list the tabs the miss is about — every tab for an unscoped miss; for a scoped miss fewer (a miss on one window's tab lists that window's tabs, a window-level miss lists each window's current tab) — each with its URL shown as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says, and, whenever it lists any URL, MUST say that `safari-browser documents` prints the URLs in full (an empty listing has no URL to say it about), so the user can correct their target from the listing or, when the difference is in a query, from `safari-browser documents`. A missing window named by `--window-id` is the exception: it names one window and SHALL list no tab, except that with `--profile` it SHALL list that profile's windows, a window whose enumeration record has an id by that id and one whose record has none by Safari's number, marked `(no window id)`. A `--window N` that was resolved to its window id at command start (see "Window number resolved to its id at command start") and whose window or tab is gone later in the command is item 8 below, not item 2. When the system enumerates Safari again to list what is open after a miss and that enumeration fails, the listing SHALL be one note saying that the open tabs could not be listed, naming only the kind of failure (an AppleScript error code, a timeout, a malformed list) and never the error's own text; it SHALL NOT say that no document, or no window of a profile, is open, and the hint SHALL NOT say that listed entries carry coordinates (#362).

With `--profile`, `--window N` counts only that profile's windows, while a listing shows Safari's own window numbers, so a number copied from a listing into `--window N` with `--profile` can select another window (#362). When the target carries `--profile` (for item 2, when the target carries it or its caller passes it beside the target), the listings of the following misses SHALL name each listed window's id beside Safari's own window number (`window 3 tab 1 (window id 4711): …`), and an entry from an enumeration record that carries no id SHALL say `(no window id)` instead. Their hint SHALL NOT point at `--window N` with `--profile`, and SHALL say how each kind of entry is targeted: an entry that names an id with `--window-id W`, adding `--tab-in-window M` where the entry names a tab, with or without `--profile` (for item 7, without `--profile` or with the profile its brackets name); an entry marked `(no window id)` with `--window N`, adding `--tab-in-window M` where the entry names a tab, without `--profile`. When every entry names an id the hint gives only the first way, when no entry does only the second, and when the listing has both kinds of entry it gives both, each for its kind:

1. a resolved tab whose window is no longer there when the resolver checks it again: a `.resolvedTab` or `.anchoredCurrentTab` target that re-enters the resolver (`listing(_:within:scope:)`);
2. a tab that disappeared during a command, as `runTargetedAppleScript` translates the error, when the target carries the profile or its caller passes the profile beside a target that does not. The callers that pass it are these, and only these: `get url`, `get title` and `get source`; the bridge's text read (`getCurrentText`), which passes the profile so that the bridge treats it as it treats the three readers above, although no command passes a profile to it: the `get text` command resolves its target before calling it and passes none, so `get text` itself is unchanged (see the #368 exception); the JavaScript dispatch of `doJavaScript` for a `--window N` or `--window N --tab-in-window M` target that is still a position because its window id could not be read at command start (#354); and `close`. The miss line of this translation repeats the target as it was given to the translation: what was typed, which for `--window N --profile P` is the profile's ordinal while the entries show Safari's numbers, or, for `close`, the Safari number the resolver produced;
3. a URL target (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) that matches no tab;
4. `--window N --tab-in-window M` whose tab number is out of range in that window;
5. `--document N` with `N` below 1, which only a direct caller of the resolver can produce: the command line rejects `--document` below 1 before any target is resolved;
6. `--document N` beyond the last tab, whose entries name windows, not tabs;
7. a target other than `--window-id` whose `--profile` matches no open window when the resolver filters the windows by profile (`pickNativeTarget`). Its listing names every open window, each with its id and then its profile in brackets, or `[(no profile)]` for a window that has none (no `--profile` selects such a window) (`window 2 (window id 303) [Work]: …`). The id, or `(no window id)`, comes before the bracketed profile because the profile is read from the window name, which for a window without a profile prefix is the page title and can hold any text: the hint SHALL read which entries carry an id only from the text before the bracket, which the system writes from numbers, so that no profile name (one that spells `] (window id 999): `, or one that holds a line separator) changes which ways to retarget the hint gives (#374). Its hint says that no window of that profile is open; when some listed window has a profile, that the listed windows belong to other profiles and to check the `--profile` name against them, and when none has, that none of them has a profile and no `--profile` selects them; when some listed entry names an id, that `--window-id W` selects that window without `--profile`, or, where its brackets name a profile, with that profile (not with the `--profile` that was given, which matches no window); and that an entry without an id is targeted with `--window N` without `--profile`. When no entry names an id, the hint gives only that last way. The other misses for a profile with no open window (a `--window-id` target, the translation in item 2, a resolved tab that carries the profile, and `tabs` when the profile's last window closes during the command and its record carried an id; when the record had none, `tabs` resolves what was typed again and gets this item's listing) list only the note `(no window of profile "P" is open)`, under the last exception below.
8. a `--window N` or `--window N --tab-in-window M` target resolved to its window id at command start whose window or tab is gone later in the command (#354). Its pattern names what was typed and the id, `window N (window id W at command start)` or `window N tab M (window id W at command start)`. A tab that is gone from a window that is still open lists that window's tabs, with or without `--profile`. A window that is gone lists, when the caller passes the profile beside the target (the callers of item 2 and every command that passes `--profile` to each call), that profile's tabs, or the note `(no window of profile "P" is open)`; without the profile it lists one note, which says that the command did not move on to the window now in that position and is one of two, a closed list: (i) when a lookup that names only the window did not find it (a read of its position, or an enumeration), the note says the window is no longer open; (ii) when the failed step named the window's current tab and nothing is looked up afterwards (a target without `--tab-in-window`), the note says that the window, or its current tab, could not be found, because a window that has no tab gives that step the same answer. When the listing of a pinned miss holds only notes, its hint is one of three, a closed list, and each points at `safari-browser documents` and says the command did not move on to the window now in that position: (a) the listing says the current tab could not be read (the anchor of `js`, `wait` or `save-pdf` got no answer): the window could not be read just now, and nothing says it closed; (b) the pattern names a tab: the window is no longer open, or no longer has that tab; (c) otherwise: the window is no longer open, or its current tab could not be found (the note above the hint says which of the two is known). A listing whose follow-up enumeration failed gets the hint of the scenario "the enumeration after a miss fails" instead, whatever the pattern.

This list is closed: no other listing is promised to name window ids, by analogy or otherwise. These listings under `--profile` do not, each for its own reason:

- the window-out-of-range misses of `--window N` and `--window N --tab-in-window M` label each window by the profile's own ordinal, adding `(Safari window N)` where the two differ, and `--window N` takes that ordinal correctly under `--profile`; their hint asks for `--window N` alone (see the paragraph on entries that name a window below);
- a `--window-id` miss under `--profile` (whose listing `tabs` also reports when the window it read closed) and `--window-id W --tab-in-window M` with a tab out of range name each window that has an id by that id alone (`window id 303: …`), with no Safari number beside it. A record without an id is named by Safari's number instead (`window 3 (no window id): …`), and the hint treats these entries as it treats the entries of the list above, with and without an id;
- the translation for callers that hand it a positional target without the profile, which are not yet scoped; they list every profile's tabs with Safari's numbers. `upload --native` and `upload --allow-hid` (the preflight URL read and the click) and the window check of `screenshot` build that target from the Safari window number the resolver produced, whatever target flag was given; only #353 (native-path commands by window id) removes it. The follow-up reads (length, progress, chunks, cleanup) of a large JavaScript result (`doJavaScriptLarge`, which `snapshot` uses) were such callers until #372; they now receive the target that the call resolved within the profile before it stored the result (the requirement "A large JavaScript result under a profile resolves a positional target once"). Where that resolution is still a position, because the enumeration record carries no window id, a miss that those reads report lists every profile's tabs with Safari's numbers, as before;
- `ambiguousWindowMatch` is a different error, and it is outside the scope of #362 by the maintainer's decision. Under `--profile` its candidates still show Safari's numbers beside advice about `--window N`, which is tracked in #370;
- the translation in item 2 for a target that `--profile` resolved to a position because its enumeration record carries no window id, when the target reaches the translation without the profile (as through `get text`): it lists every profile's tabs with Safari's numbers and no ids (#368);
- the listing that the `--first-match` fallback gives when nothing matches names every window, not only the profile's, and it is reached only after the profile's windows matched more than once, so it is not reached;
- a listing that is empty or made only of notes, such as `(no window of profile "P" is open)`, names no window and so no id. The hint of such a positional miss cannot name ids either: it says that no tab is listed, to read coordinates from `safari-browser documents` and to use `--window N --tab-in-window M`, or `--window N` alone when the miss names a window and no tab (`window 4`), warning that under `--profile` N counts only that profile's windows.

A positional hint for entries that carry no window id SHALL name `--tab-in-window M` only where an entry names a tab (#371). When every entry names a tab (`window 2 tab 1: …`) it asks for `--window N --tab-in-window M`, as before. When no entry names a tab (a window number out of range, whose entries are `window 1: …` or `window 1 (Safari window 2): …`, and `--document N` beyond the last tab without `--profile`, whose entries are `window 1: … (1 tab(s))`) it SHALL say that each entry names a window, not a tab, and ask for `--window N` alone, the number after `window` in the entry; for a `--document N` miss it also says how `--document N` numbers the tabs. A listing with both kinds of entry, which no producer builds, asks for `--window N`, adding `--tab-in-window M` where the entry names a tab. `tabs` accepts `--window N` and `--window-id W` and rejects `--tab-in-window`; `tabs --window N` for a window that is not open, with or without `--profile`, and `tabs --window N` with no Safari window at all SHALL get a hint that does not name `--tab-in-window`. (A `tabs` miss whose listing holds an entry marked `(no window id)` still gets the hint for such entries, which adds `--tab-in-window M` where the entry names a tab; none of its entries does.)

Under `--profile`, the listings of items 1 to 5 and 8 have no tab to name when the windows they are about have no tabs. Such a listing SHALL NOT be passed empty, because an empty listing renders as `(no Safari documents are currently open)`, a claim nobody checked: Safari has windows open, that profile's among them (#373). (The listing of item 7 is empty only when Safari has no window at all, and stays empty.) It SHALL be one note that says what the enumeration found. A listing of the profile's tabs (items 1, 2, 3 and 5, and the gone window of item 8) SHALL be `(no window of profile "P" has a tab)` when windows of the profile are open and none has a tab; the translation in item 2 SHALL say `(no window of profile "P" is open)` only when the enumeration lists no window of that profile. A listing of one window's tabs (item 4, `--window-id W --tab-in-window M` with a tab out of range, and the open window of item 8) SHALL be `(the window has no tabs)` when that window has none. These notes begin with `(`, so the hint is the one a listing without entries gets. Without `--profile` an empty listing is unchanged: it still renders as `(no Safari documents are currently open)`, also when it is the listing of one window that has no tabs while other windows have some.

#### Scenario: URL substring with no matching document

- **WHEN** Safari has documents `[https://web.plaud.ai/, https://platform.claude.com/]`
- **AND** user runs `safari-browser get --url xyz url`
- **THEN** the system SHALL throw `documentNotFound` with `pattern: "xyz"` and `availableDocuments` listing both URLs
- **AND** the error description SHALL contain both `https://web.plaud.ai/` and `https://platform.claude.com/`

#### Scenario: Window index out of range

- **WHEN** Safari has one window
- **AND** user runs `safari-browser get --window 5 url`
- **THEN** the system SHALL throw `documentNotFound` identifying the requested window index
- **AND** the error description SHALL list available windows

#### Scenario: a window number out of range asks for a window only

- **WHEN** Safari has three windows
- **AND** user runs `safari-browser tabs --window 9`
- **THEN** the listing names each window, as in `window 1: …`
- **AND** the hint says that each entry names a window, not a tab, and asks for `--window N`
- **AND** the hint does not name `--tab-in-window`, which `tabs` rejects

#### Scenario: a tab number out of range still asks for a window and a tab

- **WHEN** Safari window 2 has two tabs
- **AND** user runs `safari-browser get --window 2 --tab-in-window 99 url`
- **THEN** the listing names the two tabs of window 2, as in `window 2 tab 1: …`
- **AND** the hint asks for `--window N --tab-in-window M`

#### Scenario: a miss under a profile names window ids

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404
- **AND** user runs `safari-browser get --url xyz --profile Work url` and no tab of `Work` matches
- **THEN** the listing names `window 2 tab 1 (window id 303): …` and the other tabs of `Work` the same way, and no tab of another profile
- **AND** the hint points at `--window-id W --tab-in-window M`
- **AND** `--window-id 303 --tab-in-window 1 --profile Work` selects the tab the first entry names

#### Scenario: a profile whose windows have no tabs

- **WHEN** the windows of the profile `Work` are open and none of them has a tab, and a window of another profile has tabs
- **AND** user runs `safari-browser get --url xyz --profile Work url`
- **THEN** the listing is the one note `(no window of profile "Work" has a tab)`
- **AND** the error does not say that no Safari documents are open, nor that no window of the profile is open

#### Scenario: a tab that disappeared while the profile's windows have no tabs

- **WHEN** a command's target under `--profile Work` is gone when the command reads it, and the enumeration that follows lists a window of `Work` that has no tabs
- **THEN** the listing is the one note `(no window of profile "Work" has a tab)`, not `(no window of profile "Work" is open)`

#### Scenario: a profile with no open window lists the others with their ids

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and no window of the profile `Wrok` is open
- **AND** user runs `safari-browser tabs --profile Wrok`
- **THEN** the listing names every open window with its id and its profile, as in `window 2 (window id 303) [Work]: …`
- **AND** the hint says that no window of that profile is open and points at `--window-id W`, not at refining a `--url` substring and not at `--window N`
- **AND** `--window-id 303`, with or without `--profile Work`, selects Safari window 2

#### Scenario: a profile name that spells an id label does not change the hint

- **WHEN** no window of the profile `Wrok` is open, and the one open window has no window id in its enumeration record and a window name that gives it the profile `x] (window id 999): y`
- **AND** user runs `safari-browser tabs --profile Wrok`
- **THEN** the listing is `window 1 (no window id) [x] (window id 999): y]: …`
- **AND** the hint does not offer `--window-id W`, and says that the listed window is targeted with `--window N` without `--profile`

#### Scenario: a profile name that holds a line separator keeps both ways to retarget

- **WHEN** no window of the profile `Wrok` is open, one open window has a window id and another has none, and both have a profile name that holds U+2028
- **THEN** the hint gives `--window-id W` for the entry that names an id and `--window N` without `--profile` for the entry marked `(no window id)`

#### Scenario: the enumeration after a miss fails

- **WHEN** a command's target was found, is gone when the command reads it, and the enumeration that would list the open tabs fails with AppleScript error -1712
- **THEN** the error lists one note saying the open tabs could not be listed, with `AppleScript error -1712`
- **AND** the error does not say that no document is open, nor that no window of a profile is open, and contains no text of the AppleScript error message

#### Scenario: the enumeration after a miss comes back malformed

- **WHEN** a command's target is not found and the enumeration that would list the open tabs fails with `windowEnumerationCorrupt`
- **THEN** the error lists one note saying the open tabs could not be listed, naming a malformed list
- **AND** the note contains no text of the corruption reason

#### Scenario: a pinned window that closes under a profile lists the profile's tabs by id

- **WHEN** the windows of the profile `Work` are Safari windows 2 and 3, with ids 303 and 404, and user runs `safari-browser get url --window 2 --profile Work`
- **AND** window 404 closes after the command read its id and before it reads the URL
- **THEN** the pattern is `window 2 (window id 404 at command start)`, the listing is `window 2 tab 1 (window id 303): …` and the other tabs of `Work`, and no tab of another profile
- **AND** the hint points at `--window-id W`, not at `--window N`
