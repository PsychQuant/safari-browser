## MODIFIED Requirements

### Requirement: Take window screenshot

The system SHALL capture the Safari front window using `screencapture -l <windowID>` and save it to the specified path (default: `screenshot.png`). Without a targeting flag and without Accessibility the window is found by the name of Safari's front window; when no name of a window can be read, which is commonly the missing Screen Recording permission, the first Safari window that is higher than 100 points is taken, and a warning on stderr SHALL say so and name `--window N`. When there is none, the command SHALL fail.

No executable check: which window is taken is decided from the list of windows of the machine that runs the tests.

#### Scenario: Screenshot with default path

- **WHEN** user runs `safari-browser screenshot`
- **THEN** a PNG file is saved to `screenshot.png` in the current directory

#### Scenario: Screenshot with custom path

- **WHEN** user runs `safari-browser screenshot /tmp/page.png`
- **THEN** a PNG file is saved to `/tmp/page.png`

### Requirement: --element fails closed on no match, multi-match, zero-size, outside-viewport, and invalid selector

The system SHALL define six distinct fail-closed error paths for `--element`, each throwing a specific error case with a recovery hint:

1. When `querySelectorAll(selector).length == 0`, the system SHALL throw `elementNotFound(selector:)`.
2. When length > 1 AND `--element-index` is not supplied, the system SHALL throw `elementAmbiguous(selector:, matches:)` where `matches` contains, for each match in document order, the bounding rectangle, a compact attribute string (`tag.class#id`), and a text snippet (first 60 characters, whitespace-trimmed, or nil if no text content).
3. When `--element-index N` is supplied but N exceeds the match count OR N < 1, the system SHALL throw `elementIndexOutOfRange(selector:, index:, matchCount:)`.
4. When the selected element's `getBoundingClientRect()` returns width ≤ 0 OR height ≤ 0, the system SHALL throw `elementZeroSize(selector:)`.
5. When the selected element's rectangle extends beyond `window.innerWidth` or `window.innerHeight` (partially or fully outside the viewport), the system SHALL throw `elementOutsideViewport(selector:, rect:, viewport:)`. The system SHALL NOT automatically scroll the element into view.
6. When `querySelectorAll` raises a `SyntaxError` due to an invalid CSS selector, the system SHALL throw `elementSelectorInvalid(selector:, reason:)` where `reason` contains the JavaScript error message.

For each error path the system SHALL NOT write any file to the output path.

The `js` command that the errors `elementZeroSize` and `elementOutsideViewport` suggest SHALL have its code as one word in single quotes, so that it means the same when it is copied into sh, bash or zsh, whatever the selector holds. A line break in the selector is written as an escape of JavaScript. Code with another control character in it, such as an escape character, SHALL be left out for the word `CODE`. Each of the two errors SHALL say that the command needs the flags that named the tab, and that it looks at the first match.

#### Scenario: --element with no match fails closed

- **WHEN** the user runs `safari-browser screenshot /tmp/out.png --element "#does-not-exist"`
- **AND** the selector matches no elements on the page
- **THEN** the system SHALL throw `elementNotFound(selector: "#does-not-exist")`
- **AND** SHALL NOT write any file to `/tmp/out.png`

#### Scenario: --element with multi-match and no index fails closed with rich error

- **WHEN** the user runs `safari-browser screenshot /tmp/out.png --element ".card"`
- **AND** the page contains 3 elements matching `.card`
- **THEN** the system SHALL throw `elementAmbiguous(selector: ".card", matches: [...])`
- **AND** the error's `matches` array SHALL contain 3 entries in document order
- **AND** each entry SHALL include the element's bounding rectangle, a `tag.class#id` attribute string, and a text snippet of up to 60 characters
- **AND** the errorDescription SHALL suggest both refining the selector and using `--element-index N`

#### Scenario: --element-index out of range fails closed

- **WHEN** the page contains 2 elements matching `.card`
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element ".card" --element-index 3`
- **THEN** the system SHALL throw `elementIndexOutOfRange(selector: ".card", index: 3, matchCount: 2)`
- **AND** SHALL NOT write any file

#### Scenario: --element on hidden element fails closed

- **WHEN** the page contains `<div id="hidden" style="display:none;">`
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element "#hidden"`
- **THEN** `getBoundingClientRect()` SHALL return width 0 and height 0
- **AND** the system SHALL throw `elementZeroSize(selector: "#hidden")`
- **AND** SHALL NOT write any file

#### Scenario: --element on element outside viewport fails closed

- **WHEN** the page contains an element positioned at (0, 5000) and the viewport height is 1080
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element "#below-fold"`
- **THEN** the system SHALL throw `elementOutsideViewport(selector: "#below-fold", rect:, viewport:)`
- **AND** the system SHALL NOT scroll the page
- **AND** SHALL NOT write any file

#### Scenario: --element with invalid selector fails closed

- **WHEN** the user runs `safari-browser screenshot /tmp/out.png --element "div[unclosed-attr"`
- **AND** `querySelectorAll` raises a `SyntaxError`
- **THEN** the system SHALL throw `elementSelectorInvalid(selector:, reason:)` with `reason` containing the JavaScript error message
- **AND** SHALL NOT write any file

#### Scenario: A command that an error suggests

- **WHEN** the error of an element without a size, or outside of the viewport, suggests a `js` command
- **THEN** a shell that reads the line gets `js` and the code, and runs nothing of the selector

##### Example: a selector with quotes and a command in it

- **GIVEN** the selector `a[title="$(printf x)"]`, followed by a `'` and a backtick
- **WHEN** the line is given to `/bin/sh`
- **THEN** its words are `safari-browser`, `js` and the code with that selector; for a selector with an escape character the code is the word `CODE`
