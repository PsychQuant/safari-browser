## MODIFIED Requirements

### Requirement: Scan interactive elements and assign refs

The system SHALL scan the current page's DOM for interactive elements and assign sequential ref IDs (`@e1`, `@e2`, ...). The element references SHALL be stored in `window.__sbRefs` as an array. The output SHALL list each element with its ref ID, tag, type, and descriptive text. That text is the `placeholder`, the `aria-label` or, when it has fewer than 60 characters, the text of the element itself, which `--page` takes from an `a` and a `button` only. A `<label>` element is not looked at. When an `input` has none of them, the forms that print a value (each one but `--json` without `--page`) print `value="…"` with its first 40 characters. What an `input[type=password]` holds SHALL NOT be printed in any form of the output, with and without `--page` and `--json`: Safari fills such a field in by itself, and what is printed ends up in a transcript or a log (#560). When it is filled in and has none of them, those forms print `value=(hidden)`.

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

- **GIVEN** a text field with `plain`, a password field with `hunter2`, an empty one, and one with `hunter2` and the placeholder `Password`
- **WHEN** `snapshot` runs, with `--compact`, `--json`, `--page` and `--page --json`
- **THEN** each lists the four fields, `hunter2` is in none, and those that print values have `plain` once and `value=(hidden)` once
