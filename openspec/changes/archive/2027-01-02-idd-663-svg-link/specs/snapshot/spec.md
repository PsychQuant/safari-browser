## MODIFIED Requirements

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
