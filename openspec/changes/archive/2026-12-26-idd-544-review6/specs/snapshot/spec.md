## MODIFIED Requirements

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
