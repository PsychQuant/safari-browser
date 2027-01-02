## MODIFIED Requirements

### Requirement: A tab resolved from a URL pattern is checked again when its content is read

When a command resolved a URL flag (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) to a tab whose window id is known, each later read of that tab through the bridge's JavaScript entry point or its read of the page's text or source (`get text` without a selector, `get source`) SHALL check first that the tab's URL still satisfies the pattern. For the first three flags the check is in the same AppleScript as the read; for `--url-regex` it is a script of its own just before it. The check and the read are separate Apple events, so a navigation that lands between them is not detected. A script that writes to the page through the same entry point (`tab unmark`, for one) is checked and made again in the same way, warnings included. What `tab unmark` writes comes from the title it read, so it SHALL write only in a tab that still has that title, whether its characters are composed or not. There are four exceptions: the page steps of `screenshot` (`--full`, `--element`) check the position of the tab, not its URL, as the screenshot specification says; the click of `upload --native` goes to the current tab of the window by its number (#353); the removal of the buffer of a failed `upload --js` goes to the place in which the last script of the upload ran, whatever address is there by then, as the file-upload specification says (the name of the buffer is its own, so nothing else is removed); and the title that an ephemeral marker replaced is put back in the page that was marked, which is told by what the marker left in it and not by its address, as the tab-ownership-marker specification says ("The marker stays with one tab").

When the check fails, or the tab or its window is gone, the pattern SHALL be looked up once more, within the profile the tab was resolved in, and the read SHALL be made again only in a tab of the same window. Otherwise the command SHALL fail and SHALL NOT print the other page's content.

With `--first-match`, a command that hands the flag to those reads SHALL apply it to that second lookup as well: when several tabs match by then, the first of them is taken, and when it is in the same window the read is made there. Once that read was answered and an empty text was not found to be a dialog's doing, a second warning on standard error names the tab; when the second lookup ends on a tab that changed again, the command fails and that warning SHALL NOT be printed. When a single tab matches by then, it is used without a warning. Two commands print no second warning: `save-pdf`, whose output has the address that was read, and `wait --js`. What a `wait` does when its tab leaves the URL is the matter of the `wait` specification, which says that the wait fails; `wait --js` does not do that yet when another tab matches (#475).

When a later read of a long element comes to a tab that has no such element, `get text` and `get html` SHALL fail with the error for an element that was not found. The later reads of one command (a text or HTML too long for one answer, the steps of `find`, the second read of `snapshot`, `js --large`) SHALL go to the tab the read before them was answered by, so that tab is looked up once and named once. What a read in parts stored is in the page of one tab: when that tab changes in the middle, the command fails. `find` with `fill` SHALL take one step, which looks for the element and fills it, so no other tab can come in between. `find` with `click` SHALL take two: the first looks for the element, scrolls to it and looks at what covers it, and the second clicks it. The element that `find` found is in the page of one tab as well: when the second step comes to another tab, or the page no longer has the element, the command SHALL fail and SHALL NOT click or fill anything, not an element that an earlier `find` left there either. When `js` sent its code to another tab than the one whose address it had read, that address SHALL NOT be used to tell a navigation. When the code itself took its tab away from the pattern, `js` SHALL report that navigation, whether no other tab, one or several match by then, and SHALL NOT name another tab: nothing ran there. It SHALL report a navigation only for code that is known to run: code that parses here in one of the two forms, or whose reply said that its result is ready to be read, or whose result had a length when it was asked for, which an empty result has too. For other code (it parses in neither form here, or is too long to be checked) the page can have left by itself at any moment, so `js` SHALL fail then, SHALL NOT say that the code navigated the page or ran, and SHALL NOT send it in its second form once it has seen, when it read the address after the first form, that the page changed. The check and the second form are separate steps: a page that leaves between them is not seen by that check, and the second form then goes to the page that came. With a URL flag the second form is a read like the others of this requirement: when the tab no longer matches, it is looked up once more in the same window, and the form goes to another tab there that matches. `js --large` reads its result in steps, so its tab can also be closed or moved in between. It SHALL compare the addresses of all tabs of the window from before the code was sent with those afterwards, and SHALL report a navigation only when the tab at its place shows another address, the tabs to its left show what they showed, and those to its right are all still there in their order; tabs that were opened meanwhile do not matter. It SHALL NOT report one when the address the tab had is on the right once more than before, because a new tab in front of it pushed it aside, or when its place shows the address the next tab had, because it was closed. A navigation to the address of the next tab, and one whose code opened a second tab at the old address on its right, look the same and are not reported either. Otherwise it SHALL fail, also when the code did navigate its tab and another tab was closed, moved or navigated meanwhile. This holds for every target, with and without a URL flag, but a command whose target is the current tab of a window fails before that when another tab has become the current one, as it does elsewhere. Safari has no id for a tab, so one case looks the same and is taken for a navigation: the tab is closed and a new one is opened in its place, as when the tab was the last one. When a new tab comes in front of a tab that navigates as well, the address that is reported is the one of the new tab. A navigation of that tab that somebody else made meanwhile is taken for one of the code. Without `--large`, and with it when Safari gave no id for the window of the target, only the address at the position of the tab is compared, so a tab that is closed right after the code ran can be taken for one that navigated. A step of `exec` that a daemon runs itself prints none of these warnings, as it does not print the first one; a step that `exec` runs as a command of its own prints what that command prints. `get text`, `get html`, `get value` and the element read of `save-image` hand the flag on. `save-image --with-cookies` SHALL NOT: with several other matches it fails as ambiguous. A single other match in the same window is still used there, and the cookie download then looks its target up for itself, so the two steps are not guaranteed to run in one tab.

#### Scenario: A resolved tab that navigates before get text reads it

- **WHEN** a URL flag matches one tab, and that tab navigates to a URL the pattern does not match after the resolution and before the read
- **THEN** `get text` fails with the target-changed error
- **AND** prints no text

##### Example: each URL flag

| Flag | Tab at resolution | Tab at the read | Result |
| ---- | ----------------- | --------------- | ------ |
| `--url w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-exact https://w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-endswith w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-regex w1\.example/2$` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |

#### Scenario: The tab leaves the pattern before its source is read

- **WHEN** a URL flag was resolved to a tab, and that tab navigates away from the pattern before `get source` reads it
- **THEN** the source of that other page is not printed

##### Example: the source of the named page

- **GIVEN** `get source --url a.example --first-match` with tabs 1 and 2 of one window, and tab 1 navigates elsewhere right after the first lookup

| Tab 2 shows | Result |
| ----------- | ------ |
| `https://a.example/2` | the source of tab 2 |
| `https://b.example/2` | target changed, and nothing is printed |

#### Scenario: The first match navigates away before the read

- **WHEN** `--url w1.example --first-match` was resolved to tab 1 of a window whose tabs 1, 2 and 3 match, and tab 1 navigates elsewhere before the read
- **THEN** the read is made in tab 2 of that window
- **AND** standard error names tab 2 in a second `--first-match` warning

##### Example: each command

| Command | First read goes to |
| ------- | ------------------ |
| `get text` | tab 2 |
| `get text "#sel"` | tab 2 |
| `get html "#sel"` | tab 2 |
| `save-image out --element svg` | tab 2 |

##### Example: get value

- **GIVEN** the same window, and tab 1 navigates elsewhere right after the first lookup
- **WHEN** `get value "#f" --url w1.example --first-match` runs
- **THEN** the value is read in tab 2, and standard error names tab 1 and then tab 2

##### Example: a long text

- **GIVEN** the same window, tab 2 holds a text too long for one answer, and tab 1 navigates elsewhere before the first read, or only before the text is read in parts
- **WHEN** `get text --url w1.example --first-match` runs
- **THEN** the whole text of tab 2 is printed, the tabs were listed twice, and standard error names tab 1 and then tab 2, each once

##### Example: tab unmark

- **GIVEN** tab 1 has a marked title and tab 2 has the title `second`, marked or not, and tab 1 navigates elsewhere after the first lookup
- **WHEN** `tab unmark --url w1.example --first-match` runs
- **THEN** the title of tab 2 is `second` without a marker, and no tab gets a title of another

##### Example: tab unmark, composed characters

- **GIVEN** a marked title with `が` and `é` as single characters, and a script that arrives in Safari with them decomposed
- **WHEN** `tab unmark` runs
- **THEN** the marker is gone and the title reads as before

##### Example: js --large, before the code is sent

- **GIVEN** tabs 1 and 2 match, and tab 1 leaves the pattern after `js --large '__reload()'` made the place for its result there
- **WHEN** the code runs in tab 2 and replaces the page at the same address
- **THEN** the command fails because the page was replaced, no navigation is reported, and tab 2 is named once

#### Scenario: The cookie download does not follow the first match

- **WHEN** `save-image --with-cookies` was resolved with `--first-match`, the tab navigates elsewhere before the read, and several other tabs match
- **THEN** the command fails as ambiguous and reads no tab

##### Example: several other matches

- **GIVEN** tabs 1, 2 and 3 of one window match `w1.example`, and tab 1 navigates elsewhere right after the first lookup
- **WHEN** `save-image out --element img --with-cookies --url w1.example --first-match` runs
- **THEN** it fails with the ambiguous-match error, and standard error names tab 1 only

#### Scenario: The code of js navigates its own tab

- **WHEN** `js` runs code in the tab `--url` found, and the code takes that tab to an address the pattern does not match
- **THEN** the command reports the navigation and the new address, and the exit code is 0

##### Example: with and without another match

- **GIVEN** `--url w1.example --first-match` found tab 1, and tab 2 matches as well, or no other tab does
- **WHEN** the code, with and without `--large`, takes tab 1 to `https://elsewhere.example/home`
- **THEN** the note names that address, and no warning names tab 2

##### Example: two more tabs that match

- **GIVEN** `js --large --url w1.example` found tab 1, the only one that matched
- **WHEN** two tabs that match are opened, and the code takes tab 1 to `https://elsewhere.example/home`
- **THEN** the note names that address, and the exit code is 0

##### Example: two more tabs that match, without --large

- **GIVEN** the same, and code that gives 300,000 characters
- **WHEN** `js` runs without `--large`, and the tabs change before the result is read back
- **THEN** the note names that address, and the exit code is 0

##### Example: a window without an id

- **GIVEN** `js --large` whose target is the front window by its position, because its id could not be read
- **WHEN** the address at that position is another one after the code ran
- **THEN** that counts as a navigation, as it does without `--large`

#### Scenario: Code that is not known to run

- **WHEN** `js` was given code that parses in neither form here, or that is too long to be checked, and the page goes to another address while the command runs
- **THEN** the command fails, and does not say that the code navigated the page

##### Example: at any moment, for any target

- **GIVEN** `js 'var ('`, with and without `--large`, and with no target, `--window 1`, `--url w1.example` or `--url w1.example/1`
- **WHEN** the page goes from `https://w1.example/1` to `https://w1.example/new` by itself after any one of the scripts that the command sends
- **THEN** the exit code is not 0, and standard error does not say that the code navigated the page

##### Example: after the second form

- **GIVEN** `js '1 +'`, for which neither form gives a reply
- **WHEN** the tab is found at another address after the second form
- **THEN** the command fails and says that it is not known whether the code ran, and the code was sent twice, once in each form

##### Example: code that is too long to be checked

| `js` with more than 1,000,000 characters; the result is 300,000 characters, or with `--large` also empty or one newline | The page leaves | Result |
| --- | --- | --- |
| `--large` | right after the code was sent, to an address `--url` does not match | fails, no navigation is reported |
| `--large` | after the length of the result was read, to an address that `--url` matches, or not | the navigation is reported, exit code 0 |
| without `--large` | after the reply said that the result is ready to be read, to either | the navigation is reported, exit code 0 |

#### Scenario: The tab of js --large goes away while its result is read

- **WHEN** the tab in which `js --large` ran its code is closed or moved before the result was read
- **THEN** the command does not say that the code navigated the page, and fails unless the tab is found again where it moved to

##### Example: closed and moved

- **GIVEN** `js --large --url w1.example --first-match` stored a result of 300,000 characters in tab 1, and tab 2 matches as well, or not
- **WHEN** tab 1 is closed, or moved behind the others, before the first part is read
- **THEN** standard error names no address the code went to, and the exit code is 0 only for the moved tab when no other one matches

##### Example: what the tabs show

- **GIVEN** a window with the tabs 1, 2 and 3, and code that ran in tab 2

| Meanwhile | A navigation is reported |
| --- | --- |
| tab 2 went to another address, with or without a new tab next to it or at the end | yes |
| tab 2 went to another address, and tab 1 or tab 3 did so too, or tab 3 was closed | no |
| tab 2 was closed, with or without a new tab at the end | no |
| tab 2 was closed, a new tab came at the end, and the tab now at 2 went to another address | no |
| tab 2 was moved to the end | no |
| a new tab came in front of tab 2 | no |
| tab 2 was closed, and a new tab with the address of tab 3 came at the end | no |
| tab 2 went to the address of tab 3 | no |
| (the code ran in tab 3) tab 3 was closed and a new tab came in its place | yes |

#### Scenario: The tab goes away between two steps of find

- **WHEN** `find` with `click` and `--first-match` found an element in tab 1, tab 1 leaves the pattern before the click, and tab 2 matches
- **THEN** the command fails and nothing is clicked in either tab

##### Example: click and fill

- **GIVEN** an earlier `find` left another element in tab 2
- **WHEN** `find role x click` comes to tab 2 for its second step
- **THEN** that element gets no click, and the exit code is not 0
- **AND** `find role x fill hello` has no second step: the element gets its value in the tab in which it was found

##### Example: how often the page is asked

| `find role x` with | scripts that run in the page | events of the element |
| ------------------ | ---------------------------- | --------------------- |
| `click` | 2 | one `click` |
| `fill text` | 1 | `input`, then `change` |

#### Scenario: The second choice navigates away too

- **WHEN** the tab the second lookup picked navigates elsewhere before it is read
- **THEN** the command fails with the target-changed error
- **AND** standard error holds only the first `--first-match` warning

##### Example: get text and get value

- **GIVEN** tabs 1, 2 and 3 of one window match `w1.example`, tab 1 navigates elsewhere after the first lookup and tab 2 after the second
- **WHEN** `get text --url w1.example --first-match` or `get value "#f" --url w1.example --first-match` runs
- **THEN** it fails with the target-changed error, two lookups were made, and one warning was printed

#### Scenario: A tab that navigates during upload --js

- **WHEN** the tab of `upload --js --url w1.example/2` navigates to a URL the pattern does not match while the file is being transferred, and no other tab matches
- **THEN** the command fails and puts nothing into the file input

##### Example: the tab leaves the pattern

- **GIVEN** the tab navigates right after the page side of the transfer was prepared
- **WHEN** the next step looks the pattern up
- **THEN** the command fails with the document-not-found error, and no script that sets the input's files is sent
