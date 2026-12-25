## MODIFIED Requirements

### Requirement: URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment

A query string can be a credential: signed links keep their signature there, and an OAuth callback keeps its code or token in the query or fragment. The places below SHALL show the URL of a tab with these removed, each marked where it was:

- everything from the first `?` or `#`, followed by `?…` when a query was removed or `#…` when only a fragment was;
- the credentials of an authority (`user:pass@`), replaced by `…@` — including those of a URL that appears inside the path (`https://proxy.example/https://user:pass@host/`);
- path parameters (`;jsessionid=…`), replaced by `;…` up to the next `/`;
- the whole content of a `data:` or `javascript:` URL, shown as `data:…` / `javascript:…` (a closed pair; every other scheme is an address and keeps its path);
- whatever follows the first 200 scalars of scheme, host and path, ending in `…`.

The `?`/`#` cut SHALL NOT depend on the URL having a hierarchical form (`about:blank#x` is cut the same way), and the delimiters SHALL be found among Unicode scalars, so that a combining mark after `?` or `#` cannot hide them. The redaction SHALL be idempotent. The places are a closed list of seven, and no other place is covered on the ground that it resembles one:

1. the listing of open tabs in `documentNotFound`;
2. the candidates of `ambiguousWindowMatch`;
3. the "Target position now shows" line of `targetTabChanged`;
4. the stderr warning that `--first-match` writes, and the listing it gives when nothing matches;
5. the note that `js` writes to stderr when the code navigated the page;
6. the error `upload` raises when the page navigated away during the upload;
7. the warning `open` writes when a tab still runs the PDF it was navigated away from (#322).

The redaction SHALL be applied where the error's payload is built, because the `error` field of a daemon's log line prints the payload rather than the rendered description (its wire error is the rendered one where there is one, #379). `ambiguousWindowMatch` also redacts when it renders, which is harmless because the redaction is a fixed point. `targetTabChanged` carries its URL as a `RedactedURL`, a type that redacts what it is built from and has no string-literal conversion, so its payload cannot hold an unredacted URL; no producer passes a URL to it yet (all three pass none), so that guarantee is for the first one that does. `documentNotFound` has no such type: its strings are redacted where each of its producers builds them. Labels around the URL (such as `window 1 (window id 101) [Work]:`, tab counts, `(unknown)`) SHALL be unchanged by the redaction, except that the candidates of `ambiguousWindowMatch` gain their tab number, `[window N tab M]`, because with the query removed it is what tells two tabs of one window apart. (The listings in the closed list of the requirement "Document not found surfaces discoverable error" name each window's id under `--profile`, for a different reason: see that requirement.) The messages that list URLs (the listing of `documentNotFound`, the candidates of `ambiguousWindowMatch`, and the `--first-match` warning) SHALL say that they are shown shortened and that `safari-browser documents` prints them in full — these three messages and no others, not by analogy: the `js` note, the `upload` error, the warning of `open` and the `targetTabChanged` line carry their own wording. A hint that tells the person how to retarget SHALL NOT promise that the number in front of a listed entry is what `--document N` takes: a listing can be scoped to one window or narrowed by `--profile`, and `--document N` numbers the tabs as `safari-browser documents` does. A hint SHALL NOT speak of listed URLs, or of the coordinates of listed entries, as if there were some when the listing is empty or holds only notes (#362).

Not covered, and not by analogy: the person's own input (the `--url` pattern and the description of what was expected); the output of `documents`, `tabs` and `cloud-tabs`, which the person asks for directly; the `result` field of a daemon's log line, which records what a command returned (#230); and the URLs of resources a command fetches or a page loads (`save-image` download errors, for example), which are a different class: what `save-image` prints of them is in the `save-image` specification (#229). A secret that is part of the path (a reset link `/reset/<token>`, a webhook path) is not recognisable as one and is shown, because the host and path are what identify a tab; only what can be recognised is removed (a query, a fragment, credentials, path parameters, a data payload). A URL parser removes ASCII tab, LF and CR from anywhere, so the redaction removes them first, and what is shown has none. Where a parser and a plain reading of the text still differ, the redaction takes the reading that removes more: a backslash or an extra slash after a scheme begins an authority for credentials. The one exception goes the other way on purpose: the authority whose path parameters are removed starts after exactly two slashes, so in `file:///app;jsessionid=SECRET/x` the first segment is path and its parameter is removed. A URL inside a path that has fewer than two slashes after its scheme (`https:user:pw@host`) is not recognised as having an authority; Safari spells its own tab URLs canonically, and an embedded one is path text.

#### Scenario: a signed URL in the not-found listing

- **WHEN** Safari has a tab at `https://cdn.example.org/f.pdf?X-Signature=SECRET` and the person runs `safari-browser get --url typo url`
- **THEN** the error lists `https://cdn.example.org/f.pdf?…`
- **AND** the string `SECRET` appears nowhere in the error, in its payload's own description, or in what a daemon prints for the error (its wire error and the `error` field of its log line)

#### Scenario: ambiguous candidates in one window

- **WHEN** two tabs of one window match `--url cdn` and their URLs differ only in their queries
- **THEN** each candidate is listed as `[window N tab M] <scheme://host/path>?…` with its own tab number
- **AND** the message says that `safari-browser documents` prints the URLs in full and that `--window N --tab-in-window M` takes the numbers listed, and that with `--profile` the `--window` number counts only that profile's windows, whatever number is listed

#### Scenario: the first-match warning

- **WHEN** `--first-match` resolves among several tabs whose URLs carry queries
- **THEN** the stderr warning lists every candidate without its query and still says which tab was chosen
- **AND** the warning says that the URLs are shown shortened, so two entries that differ only in a part that is not shown do not read as a repeated line

#### Scenario: a navigation note

- **WHEN** `js` navigates the page to `https://app.example/cb?code=SECRET#access_token=SECRET`
- **THEN** the note names `https://app.example/cb?…` and not the code or the token

#### Scenario: an upload navigated away

- **WHEN** `upload --js` finds the page at another URL after a chunk, and the two URLs are `https://app.example/a?token=SECRET` and `https://app.example/b?token=SECRET`
- **THEN** the error names `https://app.example/a?…` and `https://app.example/b?…` and not the token
- **AND** when the two look the same once redacted (the raw URLs `https://app.example/a?token=A…` and `https://app.example/a?token=B…` both become `https://app.example/a?…`), the error says that they differ in a part that is not shown

#### Scenario: open from a PDF with a signed address

- **WHEN** `open` navigates a tab that shows a PDF, and after 5 s the tab still runs that PDF
- **THEN** the warning names the address of the PDF without its query and fragment

##### Example: the query of the PDF

- **GIVEN** the tab shows `https://conf.example/p.pdf?X-Signature=SECRET#page=1`
- **WHEN** `open https://conf.example/news` leaves it there
- **THEN** the warning names `https://conf.example/p.pdf?…`, and `SECRET` is not in it

#### Scenario: credentials and non-hierarchical URLs

- **WHEN** a tab's URL is `https://user:SECRET@host.example/x` or `about:blank#SECRET`
- **THEN** it is listed as `https://…@host.example/x` and `about:blank#…`

#### Scenario: credentials of a URL inside the path, path parameters and payload URLs

- **WHEN** a tab's URL is `https://proxy.example/fetch/https://user:SECRET@host.example/x`, `https://a.example/app;jsessionid=SECRET/next` or `data:text/plain,SECRET`
- **THEN** it is listed as `https://proxy.example/fetch/https://…@host.example/x`, `https://a.example/app;…/next` and `data:…`

#### Scenario: a scheme broken up by control characters, and extra slashes

- **WHEN** a tab's URL is `da` TAB `ta:text/plain,SECRET` (an ASCII tab inside the scheme), or `https://proxy.example/fetch/https:////user:SECRET@host.example/x`
- **THEN** it is listed as `data:…` and `https://proxy.example/fetch/https:////…@host.example/x`
- **AND** the string `SECRET` appears nowhere in what the error prints, including through `targetTabChanged`'s `RedactedURL`

#### Scenario: a very long URL

- **WHEN** a tab's URL, after the other rules have been applied, has more than 200 scalars of scheme, host and path
- **THEN** the listing shows the first 199 scalars of what is left after the other rules, followed by `…`, and a query after them is still shown as `?…`

#### Scenario: a URL with nothing to remove

- **WHEN** a listed tab's URL has no query, fragment, credentials or path parameters, is not a `data:` or `javascript:` URL and is not longer than 200 scalars
- **THEN** it is shown exactly as it is

#### Scenario: a delimiter followed by a combining mark

- **WHEN** a tab's URL contains `?` followed by U+0301 and then a query
- **THEN** the query is still removed

### Requirement: Window number resolved to its id at command start

The commands in the closed list below SHALL resolve `--window <n>`, and `--window <n> --tab-in-window <m>`, to the stable id of the window that is the `n`-th window when the command starts, once, after the command's own argument checks and before any other Apple event of the command, and SHALL then address that window as `--window-id <id>` addresses it (see "Target a window by its stable id"): without `--tab-in-window`, the current tab of that window at each Apple event; with `--tab-in-window <m>`, `tab <m> of window id <id>`, where `<m>` stays a position inside that window at each Apple event (#188). No AppleScript sent after the id was read SHALL address the target window by its position; an enumeration that lists every window is not addressing the target. `--window <n>` keeps its meaning: `n` counts windows from the front, and with `--profile <name>` it counts only that profile's windows, at the moment the command starts. Seven argument checks SHALL be made before the pin, and so before Safari is contacted; the list is closed, and only these seven are moved or kept in front of it: (1) a `scroll` direction; (2) a `set media` scheme; (3) a `press` with no key name; (4) a `find` locator; (5) an `exec` script whose `--script` file does not exist, or that does not parse or exceeds `--max-steps`; (6) `upload`'s check that the file exists; (7) `upload`'s 10 MB limit, when it takes its JavaScript path by default (with `--js` that limit is checked at parse time). The daemon's validation of a script-run request (its envelope, its script, and whether a step's command and arguments are ones it runs in-process) also comes before the attempt the daemon makes; it belongs to script-exec and is not part of this list. `find` still makes its action check ("Action must be click or fill") and its text check ("fill action requires text argument") after its lookup has run in Safari, as it did before this requirement, which does not cover them. Checks made by ArgumentParser's `validate()` run at parse time and are not part of this rule.

Without `--profile`, the id SHALL be read with one query that names window `n` (with `--tab-in-window <m>`, the same query SHALL also read the window's tab count, and the id SHALL be used only when `1 <= m <= tab count`); the query SHALL NOT probe for dialogs. With `--profile`, the id SHALL be the one a single profile-scoped enumeration reads for that window (for `--tab-in-window <m>`, the enumeration's tab `m` of that window), without a dialog probe; that enumeration SHALL be the profile check for the whole command, and later Apple events of the command SHALL NOT enumerate again to check the id against the profile (a window's profile does not change while it is open). Only a check made by the process that sends the Apple events SHALL count as that check. The private record of `<n>` that `exec` hands to each step with `--window-id <id>` words a miss; it SHALL NOT be taken as proof that the id belongs to the profile, whether it arrives in a command's arguments or in a request to the daemon. An id that arrives with that record under `--profile` SHALL be checked against the profile by its receiver before anything is read from or written to that window: once, when the command starts, by a command in the closed list below; once per request, by the daemon when it runs a script, and before the tab-ownership marker reads the title when the request carries one; and, by a command outside the list, exactly as a `--window-id <id>` the user typed is checked.

When the id cannot be read — no `n`-th window, a window with no tab, a tab `m` outside the window, an enumeration record without a window id, or, without `--profile`, a query that does not answer — the command SHALL keep the positional target, so that its first step fails, or runs, exactly as it did before this requirement, and SHALL write one note to stderr saying that `--window <n>` is looked up by its position at each step. `exec` is the one exception to the note: it SHALL NOT write the note for its own failed read, because the daemon, or the command of each step, makes an attempt of its own (see script-exec, "Shared target resolution"); the note is then written only by the one whose attempt fails too. `js` and `wait`, which read the id themselves together with the current tab, SHALL write the same note when that gives none and they go on with the position, inside and outside a script (#377). Under `--profile`, an enumeration that times out or fails SHALL be reported as the command's error, not retried by the first step; for `exec` that command is `exec` itself, so no step runs and no per-step result is printed (see script-exec, "Shared target resolution"). `tab is-marked` and `tab unmark` SHALL report it with the exit status they give any other error, 2, and never with 1, which `tab is-marked` gives for a tab that carries no marker; the same holds for an id of another profile refused at command start. A cancelled command SHALL stop instead.

When the window whose id was read closes before a later step, or the tab `m` of it is gone, that step SHALL fail with a document-not-found error and SHALL NOT act on the window now in position `n`, on the front window, or on any other window. The error's pattern SHALL begin with `window <n> (window id <id> at command start)` (with `--tab-in-window`, `window <n> tab <m> (window id <id> at command start)`); it SHALL end with ` (profile: "<name>")` in two cases only, a closed list: (1) the check against `--profile` of an id at command start fails, because the id is not one of that profile's windows (this is what an `exec` step, or the daemon, reports for an id of another profile), and (2) a `js`, `wait` or `save-pdf` step under `--profile` cannot read the window's current tab. A pinned window that closes after the pin SHALL NOT get the suffix. The error's listing and hint SHALL be those of item 8 of "Document not found surfaces discoverable error". `js`, `wait` and `save-pdf` steps of an `exec` run that receive the resolved id SHALL name `<n>` the same way. Commands that resolve `--profile` once and pass no profile to their later calls (`get text`, `get html`, `save-image`, `upload` on its JavaScript path, `open`) list, for a window that is gone, the note of a window that is gone, not the profile's tabs.

The commands are a closed list: `back`, `check`, `uncheck`, `click`, `console`, `cookies get`, `cookies set`, `cookies clear`, `dblclick`, `drag`, `errors`, `fill`, `find`, `focus`, `forward`, every `get` subcommand, `highlight`, `hover`, every `is` subcommand, every `mouse` subcommand, `open` when it navigates (not `--new-tab` or `--new-window`), `press`, `reload`, `save-image`, `scroll`, `scrollintoview`, `select`, `set media`, `snapshot`, every `storage` subcommand, `tab is-marked`, `tab unmark`, `type`, `upload` on its JavaScript path (`--js`, or the default without Accessibility), and `exec` (only when some step, or the tab-ownership marker, uses the exec-level target). The exceptions are also a closed list, each for its own reason: `js`, `wait` and `save-pdf` already resolve `--window <n>` once at command start and additionally require the current tab not to change; `tabs`, `tab focus`, `tab new` and `open --new-tab` read the window's id themselves before acting, and `exec` runs none of them (nor `tab <n>`, `open` or `close`) as a step, so none of them receives the id `exec` read (script-exec, Phase 1 command coverage; safari-browser#377); `tab <n>` with `--window <n>` and no `--profile` switches the tab in a single Apple event that names the window by its position (with `--profile` it uses the id the profile-scoped enumeration read); `pdf-cache get` reads one tab URL through a seam its tests inject, and nothing after it addresses the window; `close`, `screenshot`, `pdf`, and `upload` on its native paths are out of scope (safari-browser#353); `open --new-window`, `documents` and `wait <ms>` read or act on no existing tab; and a command given no targeting flag keeps the front window, looked up at each Apple event (safari-browser#287), except `open --replace-tab`, which reads the id of the front window once (navigation, "Open URL in current tab"). A command added later that composes the shared targeting options SHALL resolve `--window <n>` this way or be added to this list of exceptions.

`click --mark-tab` (and `--mark-tab-persist`) SHALL resolve the id before it reads and rewrites the title, so the wrap, the click and the unwrap address the same window by id.

`save-image` checks its target once before it reads the element. For `save-image --window <n>` without `--tab-in-window` and without `--profile`, that check SHALL be one query that names the window by the id read at command start and asks for its position, bounded at 2 seconds, and SHALL NOT enumerate the windows. A not-found answer to that query SHALL be the document-not-found error above, with the note of a window that is no longer open. Any other failure of it (a timeout, for instance) SHALL be the command's error, and the element SHALL NOT be read; before this requirement a failed id read at that point was ignored and the command went on.

The id read at command start is not carried to the next command: a second command started with `--window <n>` reads the `n`-th window again.

#### Scenario: A window raised mid-command does not redirect later steps

- **WHEN** user runs `safari-browser click --mark-tab --window 2 "#go"`
- **AND** window 2 has id 4711 when the command starts
- **AND** another window is raised to position 2 after the first Apple event
- **THEN** the title is read and wrapped, the element is clicked, and the title is unwrapped in `window id 4711`
- **AND** no AppleScript sent after the id was read addresses `window 2`

#### Scenario: A window closed mid-command fails closed

- **WHEN** user runs `safari-browser get text --window 2 "#log"`
- **AND** window 2 has id 4711 when the command starts and closes before the text is read
- **THEN** the command fails with a document-not-found error whose pattern is `window 2 (window id 4711 at command start)`
- **AND** no text is read from the window now in position 2 or from the front window

#### Scenario: A tab of a window number

- **WHEN** user runs `safari-browser get url --window 1 --tab-in-window 3`
- **AND** window 1 has id 4711 and five tabs when the command starts
- **THEN** every reference after the id was read is `tab 3 of window id 4711`

#### Scenario: The id cannot be read at command start

- **WHEN** user runs `safari-browser get url --window 5` and Safari has two windows
- **THEN** the command writes one note that `--window 5` is looked up by its position, keeps it as a position, and fails with the document-not-found error that lists the open windows, as it did before this requirement

##### Example: the note of js and wait

- **GIVEN** `js --window 2 "1"` and `wait --window 2 --js "1"`
- **WHEN** the read of the id does not answer
- **THEN** each writes the note once
- **AND** when it answers, neither does

#### Scenario: A tab outside the window at command start

- **WHEN** user runs `safari-browser get url --window 1 --tab-in-window 9` and window 1 has three tabs
- **THEN** the command keeps the positional target and fails with the document-not-found error it reported before this requirement

#### Scenario: Window number within a profile

- **WHEN** user runs `safari-browser click --mark-tab --window 1 --profile Work "#go"`
- **AND** the first window of the profile `Work` is Safari's window 3, whose id is 4711
- **THEN** the id 4711 is read from one profile-scoped enumeration at command start
- **AND** the title reads and writes and the click address `window id 4711` without enumerating the windows again

#### Scenario: A resolved id of another profile is refused by its receiver

- **GIVEN** window id 4711 belongs to profile `Home`
- **WHEN** the daemon receives a script-run request whose target is `--window-id 4711` with the private record of window number 1 and `--profile Work`
- **THEN** no step SHALL read from window 4711 and its title SHALL NOT be rewritten
- **AND** each step that uses the request's target SHALL fail with a document-not-found error whose pattern is `window 1 (window id 4711 at command start) (profile: "Work")`; a request that carries the tab-ownership marker SHALL fail as a whole with that error
- **AND** the same arguments given to `get url` SHALL fail the same way before any tab is read

#### Scenario: A stuck Safari under a profile

- **WHEN** user runs `safari-browser get url --window 1 --profile Work` and the enumeration at command start times out
- **THEN** the command fails with that timeout after one enumeration

#### Scenario: The marker probes keep their exit status when the pin fails

- **WHEN** user runs `safari-browser tab is-marked --window 1 --profile Work` or `safari-browser tab unmark --window 1 --profile Work` and the enumeration at command start times out
- **THEN** the command exits with status 2 and reads no title
- **AND** `tab is-marked` SHALL NOT exit with status 1, which means the tab carries no marker

#### Scenario: save-image cannot read the position of the pinned window

- **WHEN** user runs `safari-browser save-image out.png --element img --window 2`, window 2 has id 4711 when the command starts, and the query for the position of window id 4711 times out
- **THEN** the command fails with that timeout and reads no element

#### Scenario: A window-level miss that nothing checked

- **WHEN** user runs `safari-browser get url --window 2`, window 2 has id 4711 when the command starts, and the read of the current tab of window id 4711 answers that the object was not found
- **THEN** the command fails with a document-not-found error whose pattern is `window 2 (window id 4711 at command start)`
- **AND** its one note says that the window, or its current tab, could not be found, and does not say that the window is no longer open
- **AND** no AppleScript is sent after the failed read

#### Scenario: open --replace-tab reads the id of the front window once

- **WHEN** user runs `safari-browser open <url> --replace-tab` with no targeting flag
- **THEN** the id of the front window is read once, and the page is loaded in the current tab of the window with that id

##### Example: the front window has id 101

- **GIVEN** the front window has id 101
- **WHEN** user runs `safari-browser open https://n.example/ --replace-tab`
- **THEN** the id of window 1 is read by one AppleScript, and the script that loads the page addresses `window id 101` and not `window 1`

#### Scenario: Other targeting flags are not resolved

- **WHEN** user runs a listed command with `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--document`, `--tab`, `--window-id`, `--profile` alone, or no targeting flag
- **THEN** no AppleScript is sent to resolve a window id before the command's own steps
