## MODIFIED Requirements

### Requirement: The click goes to the marked tab

With `--mark-tab` or `--mark-tab-persist`, `click` SHALL click in the tab that was marked, or nowhere (#545). The page SHALL be known by what the mark left in it, which is checked in the same step in the page as the click. The tab is looked for at the place where it was marked, and then among the tabs of the same window that the URL flag matches or, when none was given, that show the address it had when it was marked. With a URL flag its address SHALL still match, as without a marker. When it is not found, has left the pattern, or shows another page, also one with the same address, the command SHALL fail with the error of a target that changed, and nothing is clicked. A tab whose id or number could not be read before the mark is not looked for: when it has gone, the error is the one that the target has without a marker. When a profile was given, that error would list the tabs of every profile (see `document-targeting`), so the error of a target that changed takes its place.

An answer of nothing SHALL NOT count as a click: a tab that is still loading runs no script. When the tab gives no answer to the mark itself, nothing is marked, and the command SHALL fail with an error that says so. The search goes on after such a tab, and when the marked one is not found, the error SHALL say that a tab gave no answer and that it is not known whether the element was clicked. What the page throws, for a selector that is not valid for one, SHALL be the error of the command.

The target SHALL be looked up once for the mark and the click together, so the warning of `--first-match` is written once. Only when the tab leaves the pattern between the look and the mark is it looked up once more, as for any command, and the warning written again; the tab that is found then is the marked one. With `--mark-tab-persist` the click SHALL take away what the mark left in the page.

A step of `exec` that clicks resolves its target for itself.

#### Scenario: where the click goes

- **WHEN** `click` runs with `--mark-tab` or `--mark-tab-persist`, and the tabs change between the mark and the click
- **THEN** the marked tab is clicked once, or nothing is

##### Example: where the click goes

A window with the tabs `X` at `x.example`, `One` at `a.example/1`, the current one, and `Two` at `a.example/2`, and `click a` with `--url a.example --first-match`, with `--window-id 7 --tab-in-window 2`, with `--window-id 7`, or without a target:

| Between the mark and the click | The target | What is clicked |
| ------------------------------ | ---------- | --------------- |
| `X` closes | the URL or the number | `One` |
| `One` changes its address to `a.example/other` | the URL | `One` |
| `Two` becomes the current tab | `--window-id 7`, or none | `One` |
| `One` leaves the pattern | the URL | nothing, and the command fails |
| `One` closes | any with a window or a URL | nothing, and the command fails |
| `One` loads its page anew | the URL | nothing, and the command fails; the error says that the page may have been loaded anew |

##### Example: a tab that gives no answer

- **GIVEN** the same tabs and targets
- **WHEN** `One` begins to load a page after the mark and runs no script yet
- **THEN** nothing is clicked, and the command fails with an error that says that a tab gave no answer
- **AND** when `X` closes instead, and `Two`, which comes to the place of `One`, is still loading, `One` is clicked

##### Example: a tab that is still loading when it is to be marked

- **WHEN** `One` is still loading when `click` with a marker is to mark it
- **THEN** nothing is clicked, no title is changed, and the error says that the tab gave no answer when it was to be marked
- **AND** the steps of `exec` with a marker run all the same, since one of them can wait for the page, and one line says that the title was not marked

##### Example: a selector that is not valid

- **WHEN** `click` runs with the selector `a[`
- **THEN** the command fails with what the page said about it, and the title is put back

##### Example: the tab leaves the pattern before it is marked

- **GIVEN** `--url a.example --first-match`
- **WHEN** `One` leaves the pattern after the tabs were looked up and before the mark
- **THEN** `Two` is marked and clicked, and the title of `One` is untouched

##### Example: a profile, and windows without an id

- **GIVEN** a window of the profile `Home` in front of two windows of `Work`, and Safari gives none of them an id
- **WHEN** `click a --mark-tab --profile Work` runs
- **THEN** the window of `Work` that is in front of the other is marked and clicked, and no other window is sent anything, with `--url` or `--window 1` too
- **AND** when its tab closes before the mark or after it, the error is that of a target that changed, names no tab of another profile, and the tabs are not listed once more for it
- **AND** when `--url` or `--url-regex` was given and the tab leaves the pattern after the mark, nothing is clicked
