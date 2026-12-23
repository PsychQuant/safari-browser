## MODIFIED Requirements

### Requirement: Crop to element bounding box with --element flag

The `screenshot` command SHALL accept an `--element <selector>` option. When this option is supplied, after capturing the Safari window the system SHALL crop the output PNG to the bounding rectangle of the matched DOM element, excluding everything else in the window (Safari chrome and other page content).

The system SHALL resolve the element via `document.querySelectorAll(selector)` on the resolved target document (light DOM only; Shadow DOM is out of scope). The element's bounding rectangle SHALL be read via `getBoundingClientRect()`, which returns viewport-relative points. The system SHALL translate the viewport-relative rectangle to a window-relative rectangle by adding the AXWebArea origin (obtained via `getAXWebAreaBounds`) to the element's viewport-space origin, then pass the result to the existing `cropPNG` helper.

The `--element` option SHALL require Accessibility permission (for `getAXWebAreaBounds`). When `AXIsProcessTrusted()` returns false, the system SHALL throw `accessibilityRequired(flag: "--element")` before capturing.

#### Scenario: Screenshot with --element crops to element rectangle

- **WHEN** Safari has a window showing a page with `<div id="target">` at viewport coordinates (50, 100) with size 200×150 points
- **AND** Accessibility permission is granted
- **AND** the user runs `safari-browser screenshot /tmp/target.png --element "#target"`
- **THEN** the system SHALL capture the window
- **AND** SHALL translate the element's viewport rectangle to window-relative coordinates using the AXWebArea origin
- **AND** SHALL crop the output PNG to the element's window-relative rectangle
- **AND** the output PNG dimensions SHALL match the element's size (200×150 points) scaled by the HiDPI factor

#### Scenario: --element without Accessibility is rejected

- **WHEN** `AXIsProcessTrusted()` returns false
- **AND** the user runs `safari-browser screenshot /tmp/out.png --element "#target"`
- **THEN** the system SHALL exit with `accessibilityRequired(flag: "--element")` error
- **AND** the error's errorDescription SHALL include an alternative that needs no permission: re-run without `--element` and without a flag that names a window or a tab, and crop externally
- **AND** the system SHALL NOT write any file to `/tmp/out.png`

##### Example: with and without a target

- **GIVEN** no Accessibility permission
- **WHEN** `screenshot --element h1` runs, and `screenshot --element h1 --url w2.example/1`
- **THEN** both fail with `accessibilityRequired(flag: "--element")` before anything is sent to Safari

---
### Requirement: accessibilityRequired errorDescription customizes alternative by flag

The `SafariBrowserError.accessibilityRequired(flag:)` error case's `errorDescription` SHALL produce a message whose alternative-recovery section adapts to the `flag` parameter:

- When `flag` is `"--content-only"`, the alternative SHALL suggest re-running without `--content-only` to receive a chrome-included screenshot that can be cropped externally.
- When `flag` is `"--element"`, the alternative SHALL suggest re-running without `--element` to capture the whole window, then cropping externally with tools like ImageMagick or `sips` to the element's bounding box.
- When `flag` is any other value, the alternative SHALL fall back to a generic "re-run without the flag" suggestion.

Every alternative SHALL say that without a flag that names a window or a tab the front window is captured, and SHALL NOT suggest such a flag: a named window needs the permission as well.

All message variants SHALL include the flag name verbatim, the System Settings path to grant Accessibility permission, and the rationale that JavaScript-based fallback was rejected during design for precision-sensitive operations.

#### Scenario: accessibilityRequired for --element suggests external crop

- **WHEN** an `accessibilityRequired(flag: "--element")` error is raised
- **THEN** the `errorDescription` SHALL contain the literal string `"--element"`
- **AND** SHALL contain the System Settings path to Privacy & Security → Accessibility
- **AND** SHALL suggest re-running without it to capture the whole window
- **AND** SHALL mention an external cropping tool (ImageMagick or `sips`)

#### Scenario: accessibilityRequired for --content-only suggests dropping the flag

- **WHEN** an `accessibilityRequired(flag: "--content-only")` error is raised
- **THEN** the `errorDescription` SHALL contain the literal string `"--content-only"`
- **AND** SHALL suggest re-running without `--content-only` as the alternative

##### Example: no alternative names a target

- **GIVEN** the errors for `--element`, `--content-only` and another flag
- **WHEN** their descriptions are read
- **THEN** each says what is captured without a targeting flag, and none contains `--window` or `--url`
