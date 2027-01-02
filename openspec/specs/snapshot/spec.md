# snapshot Specification

## Purpose

TBD - created by archiving change 'snapshot-refs'. Update Purpose after archive.

## Requirements

### Requirement: Scan interactive elements and assign refs

The system SHALL scan the current page's DOM for interactive elements and assign sequential ref IDs (`@e1`, `@e2`, ...). The element references SHALL be stored in `window.__sbRefs` as an array. The output SHALL list each element with its ref ID, tag, type, and descriptive text. That text is the `placeholder`, the `aria-label` or, when it has fewer than 60 characters, the text of the element itself, which `--page` takes from an `a` and a `button` only. A `<label>` element is not looked at. When an `input` that is filled in has none of them, the forms that print a value (each one but `--json` without `--page`) print `value="…"` with its first 40 characters. Without `--page`, a link that has none of them is listed with `href="…"`, the first 60 characters of its address, and with the whole address in `--json`. What an `input[type=password]` holds SHALL NOT be printed in any form of the output, with and without `--page` and `--json`: Safari fills such a field in by itself, and what is printed ends up in a transcript or a log (#560). When it is filled in and has none of the labels above, those forms print `value=(hidden)`.

#### Scenario: Snapshot a login form

- **WHEN** user runs `safari-browser snapshot` on a page with an email input, password input, and submit button
- **THEN** stdout contains lines like:
  ```
  @e1  input[type="email"]  placeholder="Email"
  @e2  input[type="password"]  placeholder="Password"
  @e3  button  "Sign In"
  ```
  and `window.__sbRefs` contains the 3 DOM elements

#### Scenario: Snapshot empty page

- **WHEN** user runs `safari-browser snapshot` on a page with no interactive elements
- **THEN** stdout is empty and `window.__sbRefs` is an empty array

#### Scenario: A password field that is filled in

- **WHEN** user runs `safari-browser snapshot` on a page with a password field that holds a text and has no `placeholder` and no `aria-label`
- **THEN** the field is listed with `value=(hidden)`, and the text is not in the output

##### Example: each form of the output

- **GIVEN** a text field with `plain`, an email field with `me@a.example`, a password field with `hunter2`, an empty one, one with `hunter2` and the placeholder `Password`, and a link to `https://w1.example/a` with a picture and no text
- **WHEN** `snapshot` runs, with `--compact`, `--json`, `--page` and `--page --json`
- **THEN** each lists the five fields and the link, `hunter2` is in none, those that print values have `plain`, `me@a.example` and `value=(hidden)` once each, and those without `--page` have the address of the link once


<!-- @trace
source: snapshot-refs
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
-->

---
### Requirement: Interactive-only filter

The system SHALL scan only interactive elements by default: `input`, `button`, `a`, `select`, `textarea`, `[role="button"]`, `[role="link"]`, `[role="menuitem"]`, `[role="tab"]`, `[contenteditable]`, and elements with `onclick` attribute.

#### Scenario: Non-interactive elements excluded

- **WHEN** user runs `safari-browser snapshot` on a page with divs, spans, and paragraphs alongside a button
- **THEN** only the button appears in the output


<!-- @trace
source: snapshot-refs
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
-->

---
### Requirement: Scope snapshot to selector

The system SHALL support `--selector` (`-s`) option to limit scanning to descendants of the first element matching the given CSS selector.

#### Scenario: Scoped snapshot

- **WHEN** user runs `safari-browser snapshot -s "form.login"`
- **THEN** only interactive elements within `form.login` are listed


<!-- @trace
source: snapshot-refs
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
-->

---
### Requirement: Re-snapshot replaces refs

The system SHALL clear and replace `window.__sbRefs` on each snapshot invocation. Previous refs become invalid.

#### Scenario: Re-snapshot after navigation

- **WHEN** user runs `safari-browser snapshot`, then navigates to another page, then runs `safari-browser snapshot` again
- **THEN** the new snapshot replaces all previous refs

<!-- @trace
source: snapshot-refs
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
-->

---
### Requirement: Compact snapshot mode

The system SHALL support `--compact` (`-c`) flag that excludes hidden elements (display:none, visibility:hidden, zero dimensions) from the snapshot output.

#### Scenario: Compact snapshot

- **WHEN** user runs `safari-browser snapshot -c` on a page with hidden inputs and visible buttons
- **THEN** only visible interactive elements appear in the output


<!-- @trace
source: parity-with-agent-browser
updated: 2026-03-28
code:
  - Sources/SafariBrowser/Commands/TabsCommand.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Sources/SafariBrowser/Commands/CookiesCommand.swift
  - Sources/SafariBrowser/SafariBrowser.swift
  - README.md
  - Tests/Fixtures/test-page.html
  - Makefile
  - Sources/SafariBrowser/Commands/DragCommand.swift
  - Sources/SafariBrowser/Commands/SetCommand.swift
  - Sources/SafariBrowser/Commands/PdfCommand.swift
  - Tests/SafariBrowserTests/E2E/E2ETests.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Tests/e2e-test.sh
  - LICENSE
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Tests/SafariBrowserTests/StringExtensionsTests.swift
-->

---
### Requirement: Depth-limited snapshot

The system SHALL support `--depth` (`-d`) option that limits scanning to elements within N levels of DOM depth from the scope root.

#### Scenario: Depth 3 snapshot

- **WHEN** user runs `safari-browser snapshot -d 3`
- **THEN** only interactive elements within 3 levels of nesting from body are listed


<!-- @trace
source: parity-with-agent-browser
updated: 2026-03-28
code:
  - Sources/SafariBrowser/Commands/TabsCommand.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Sources/SafariBrowser/Commands/CookiesCommand.swift
  - Sources/SafariBrowser/SafariBrowser.swift
  - README.md
  - Tests/Fixtures/test-page.html
  - Makefile
  - Sources/SafariBrowser/Commands/DragCommand.swift
  - Sources/SafariBrowser/Commands/SetCommand.swift
  - Sources/SafariBrowser/Commands/PdfCommand.swift
  - Tests/SafariBrowserTests/E2E/E2ETests.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Tests/e2e-test.sh
  - LICENSE
  - Sources/SafariBrowser/Commands/JSCommand.swift
  - Tests/SafariBrowserTests/StringExtensionsTests.swift
-->

---
### Requirement: Improved element descriptions

The snapshot output SHALL include element id (if present), first 3 CSS classes (if present), and disabled state.

#### Scenario: Element with id and classes

- **WHEN** an input has `id="email"` and `class="form-input lg primary"`
- **THEN** the snapshot line shows `@eN  input[type="email"]  #email .form-input.lg.primary  placeholder="Email"`

#### Scenario: Disabled element

- **WHEN** a button has the `disabled` attribute
- **THEN** the snapshot line includes `[disabled]`

#### Scenario: A link of an SVG without text

- **WHEN** a page has a link inside an SVG that has neither text nor an `aria-label`, and other elements
- **THEN** the link is listed with its address as the page wrote it, in the text and with `--json`, and the other elements are listed as well
- **AND** in the text a run of whitespace in the address is one space, so that the address stays in the line of its element

##### Example: what a link shows

| Link | Text | `href` with `--json` |
| ---- | ---- | -------------------- |
| `<svg><a href="/chart#part">` | `href="/chart#part"` | `/chart#part` |
| `<a href="/a">` on `https://w1.example/` | `href="https://w1.example/a"` | `https://w1.example/a` |
| `<svg><a href="">` | no label | left out |


<!-- @trace
source: idd-663-svg-link
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Utilities/OwnGrant.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/Exec/CommandDispatch.swift
  - Sources/SafariBrowser/Commands/WaitCommand.swift
  - CHANGELOG.md
  - Tests/SafariBrowserTests/SnapshotSVGLinkTests.swift
-->

---
### Requirement: Page flag for full page state

The `snapshot` command SHALL accept a `--page` flag. When provided, the command SHALL execute the full page state scan (as defined in the `snapshot-page` spec) instead of the default interactive-only scan. All existing flags (`-c`, `-s`, `-d`, `--json`) SHALL remain functional and combinable with `--page`.

#### Scenario: Snapshot with --page flag

- **WHEN** user runs `safari-browser snapshot --page`
- **THEN** the output is a full page state scan (accessibility tree + metadata) instead of the default interactive element list

#### Scenario: Snapshot without --page flag unchanged

- **WHEN** user runs `safari-browser snapshot` (no `--page`)
- **THEN** the output is the existing interactive element list with `@ref` IDs, identical to current behavior

<!-- @trace
source: snapshot-page
updated: 2026-04-08
code:
-->

---
### Requirement: One representation per snapshot

The page SHALL return only the requested output representation. A valid inline reply SHALL be decoded once, whatever its length, and SHALL need no further call to the page. Empty or malformed replies retain the targeted chunk fallback.

#### Scenario: One scan fits the inline budget

- **WHEN** a text or JSON snapshot with or without --page fits inline only in the requested format
- **THEN** the page is scanned once and all element references remain available.

#### Scenario: A large snapshot that Safari returns

- **WHEN** a snapshot is longer than one part of a read in parts, and Safari returns it in one answer
- **THEN** the page is called once and scanned once, and nothing is stored in it
- **AND** with `--profile` that call goes to the window of the profile, also when a window of another profile is in front

#### Scenario: A large snapshot that does not come back, under a profile

- **WHEN** `snapshot --profile Work` gets an empty answer because the snapshot is too long, and the window in front belongs to another profile
- **THEN** every call of the read in parts goes to the window of `Work`, the whole snapshot is printed, and nothing is left in the page


<!-- @trace
source: fix-pr-715-review
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/SnapshotTransferTests.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Tests/SafariBrowserTests/SnapshotPayloadTests.swift
-->

---
### Requirement: One line for each element

The text of a snapshot, with and without `--page`, SHALL have one line for each thing that it lists, whatever the page wrote in it. A line end, another control character, and a character that changes the direction of text SHALL be shown as an escape, such as `\n` or `\u{1B}`. Where the listing folds a run of whitespace into one space, as in the text of an element, a heading or an address, a line end is such a space. Other text SHALL be printed as it is. With `--json` none of these escapes is used: a line end or a control character in a value stays the one that the page wrote.

#### Scenario: A label with a line end

- **WHEN** a label, a value, a message, a title or a name that a page wrote has a line end or an escape sequence
- **THEN** the listing has no further line for it, and no character in it acts on the terminal

##### Example: a button that looks like two

- **GIVEN** a button of `type="button"` whose `aria-label` is `x`, a line end, and `@e99  button  "Pay"`
- **WHEN** `snapshot` runs
- **THEN** it prints the one line `@e1  button  aria-label="x\n@e99  button  "Pay""`

#### Scenario: The text as it is with --json

- **WHEN** the same page is read with `--json`
- **THEN** the label in the value is the one of the page, with the line end


<!-- @trace
source: idd-667-page-log
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/ErrorsCommand.swift
  - Tests/SafariBrowserTests/SnapshotLineTests.swift
  - README.md
  - Tests/SafariBrowserTests/PageLogTests.swift
  - Sources/SafariBrowser/Commands/ConsoleCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - Sources/SafariBrowser/Utilities/PageLog.swift
  - Sources/SafariBrowser/Utilities/TerminalText.swift
  - Tests/SafariBrowserTests/NamedScriptTests.swift
  - Sources/SafariBrowser/Scripts/ScriptSecrets.swift
  - CHANGELOG.md
-->

---
### Requirement: One broken character does not hide a page

A text that a snapshot takes from a page can have one half of a surrogate pair: the text was cut in the middle of an emoji, or the page wrote it so. Such a half SHALL become U+FFFD, in the text and with `--json`, and everything else SHALL be listed.

#### Scenario: A text is cut in the middle of an emoji

- **WHEN** the value of a field has 39 letters and then an emoji, and the listing takes the first 40 units of it
- **THEN** the field is listed with the 39 letters and U+FFFD, and the other elements are listed as well

#### Scenario: A whole emoji

- **WHEN** a label has an emoji that is not cut
- **THEN** it is listed as it is

<!-- @trace
source: idd-666-whole-characters
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
  - CHANGELOG.md
  - Tests/SafariBrowserTests/SnapshotLineTests.swift
-->
