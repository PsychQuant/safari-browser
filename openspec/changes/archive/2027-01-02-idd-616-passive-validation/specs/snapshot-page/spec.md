## ADDED Requirements

### Requirement: Passive validation reporting

A page scan SHALL read willValidate and validity.valid without calling checkValidity() or reportValidity().

#### Scenario: Invalid fields remain untouched

- **WHEN** a page contains an invalid required control and another barred from validation
- **THEN** only the participating invalid control is reported, with its message and no invalid event.

## MODIFIED Requirements

### Requirement: Full page state scan

When the `--page` flag is provided, the system SHALL scan the entire visible DOM using a TreeWalker and output a structured text representation of the page state. The output SHALL include:

1. **Page metadata block** — URL (`window.location.href`), title (`document.title`), loading state (`document.readyState`)
2. **Accessibility tree** — all visible elements with their implicit or explicit ARIA roles, organized by DOM hierarchy with indentation
3. **Interactive elements with @ref** — interactive elements SHALL be assigned `@eN` refs via `window.__sbRefs` (identical mechanism to the existing `snapshot` command)
4. **Non-interactive content** — headings (`h1`-`h6` with level), text nodes (trimmed, non-empty), landmarks (`nav`, `main`, `aside`, `header`, `footer`), lists (`ul`/`ol` → `li`)
5. **Live regions** — elements with `aria-live` attribute SHALL be included with their current text content
6. **Dialog state** — open `<dialog>` elements and elements with `[role=dialog][aria-modal=true]` SHALL be reported
7. **Form validation** — `input`/`select`/`textarea` elements with `willValidate` true and `validity.valid` false SHALL be listed with their `validationMessage`

Elements with `display: none`, `visibility: hidden`, or `aria-hidden="true"` SHALL be excluded from the output.

#### Scenario: Page scan of a dashboard

- **WHEN** user runs `safari-browser snapshot --page` on a page with heading, nav links, a status alert, and interactive buttons
- **THEN** the output includes a metadata block (URL, title, readyState), headings with level, nav landmark with links as `@ref` elements, the alert text, and buttons with `@ref` IDs

#### Scenario: Page scan with open dialog

- **WHEN** user runs `safari-browser snapshot --page` on a page with an open modal dialog containing a form
- **THEN** the output includes `[dialog aria-modal=true]` with the dialog's content indented beneath it, including any form fields with `@ref` IDs

#### Scenario: Page scan with form validation errors

- **WHEN** user runs `safari-browser snapshot --page` on a page where a required email field is empty and invalid
- **THEN** the output includes the email input with its `@ref` and `[invalid: "Please fill out this field"]` annotation

#### Scenario: Page scan excludes hidden elements

- **WHEN** user runs `safari-browser snapshot --page` on a page with elements that have `display: none` or `aria-hidden="true"`
- **THEN** those elements and their descendants do not appear in the output
