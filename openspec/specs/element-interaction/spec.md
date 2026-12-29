# element-interaction Specification

## Purpose

TBD - created by archiving change 'convenience-commands'. Update Purpose after archive.

## Requirements

### Requirement: Click element by selector

The system SHALL click the first element matching the given CSS selector via JavaScript `querySelector(selector).click()`.

#### Scenario: Click a button

- **WHEN** user runs `safari-browser click "button.submit"`
- **THEN** the first element matching `button.submit` is clicked

#### Scenario: Element not found

- **WHEN** user runs `safari-browser click ".nonexistent"`
- **THEN** the CLI exits with non-zero status and stderr contains "Element not found: .nonexistent"

---
### Requirement: Fill input by selector

The system SHALL clear the target input's value and set it to the given text, then dispatch `input` and `change` events. The value SHALL be written with the `value` setter found on the element's prototype chain, not by assigning to the element's own `value` property, so a value tracker that a framework installs on the element (React's controlled inputs) does not record the write and the framework's `input` handler sees the change (#385). An element with no `value` setter on its prototype chain SHALL get a plain assignment.

#### Scenario: Fill a text input

- **WHEN** user runs `safari-browser fill "input#email" "user@example.com"`
- **THEN** the input's value becomes `user@example.com` and `input` + `change` events are fired

#### Scenario: Fill a React controlled input

- **WHEN** the input is a controlled input whose value tracker is an own `value` property on the element, and user runs `safari-browser fill "input#x" "probe"`
- **THEN** the write does not go through the tracker, the `input` event reaches the framework as a change, and a re-render from the framework's state keeps `probe`

#### Scenario: Fill element not found

- **WHEN** user runs `safari-browser fill ".missing" "text"`
- **THEN** the CLI exits with non-zero status and stderr contains "Element not found: .missing"

---
### Requirement: Type into element by selector

The system SHALL append text to the target element's current value, then dispatch an `input` event. Unlike `fill`, it SHALL NOT clear existing content. The new value SHALL be written the same way `fill` writes it (the prototype chain's `value` setter, #385).

#### Scenario: Type appends to existing value

- **WHEN** the input already contains "hello" and user runs `safari-browser type "input#name" " world"`
- **THEN** the input's value becomes `hello world`

---
### Requirement: Select dropdown option

The system SHALL set a `<select>` element's value to the given option value and dispatch a `change` event.

#### Scenario: Select an option

- **WHEN** user runs `safari-browser select "select#country" "TW"`
- **THEN** the select element's value becomes `TW` and a `change` event is fired

#### Scenario: Select element not found

- **WHEN** user runs `safari-browser select ".missing" "val"`
- **THEN** the CLI exits with non-zero status and stderr contains "Element not found: .missing"

---
### Requirement: Hover element by selector

The system SHALL dispatch `mouseover` and `mouseenter` events on the first element matching the given CSS selector.

#### Scenario: Hover triggers tooltip

- **WHEN** user runs `safari-browser hover ".tooltip-trigger"`
- **THEN** `mouseover` and `mouseenter` events are dispatched on the element

---
### Requirement: Scroll page by direction

The system SHALL scroll the page in the given direction by the specified pixel amount (default 500px).

#### Scenario: Scroll down default

- **WHEN** user runs `safari-browser scroll down`
- **THEN** the page scrolls down by 500 pixels

#### Scenario: Scroll with custom pixels

- **WHEN** user runs `safari-browser scroll up 200`
- **THEN** the page scrolls up by 200 pixels

#### Scenario: Scroll directions

- **WHEN** user runs `safari-browser scroll left` or `safari-browser scroll right`
- **THEN** the page scrolls horizontally by 500 pixels in the given direction

---
### Requirement: Element interaction commands honor document targeting

All element-interaction commands (`click`, `fill`, `type`, `select`, `hover`, `scroll`, `dblclick`, `focus`, `press`, `drag`, `scroll-into-view`) SHALL execute their underlying JavaScript against the target document resolved from the global targeting flags. The default target SHALL be `document 1`. Global targeting flags (`--url`, `--window`, `--tab`, `--document`) SHALL redirect the JavaScript execution to the resolved document.

When an element cannot be located inside the resolved target document, the system SHALL throw `SafariBrowserError.elementNotFound(<selector>)`. It SHALL NOT fall back to searching other documents — targeting is strict.

#### Scenario: Click honors URL targeting

- **WHEN** Safari has two documents and user runs `safari-browser click --url plaud "button.submit"`
- **THEN** the click SHALL execute inside the document whose URL contains `plaud`
- **AND** SHALL NOT trigger any handler in the other document

#### Scenario: Fill honors window targeting

- **WHEN** user runs `safari-browser fill --window 2 "input#email" "user@example.com"`
- **THEN** the input is filled inside the document of window 2
- **AND** the same selector in window 1 SHALL remain unchanged

#### Scenario: Element not found is scoped to target

- **WHEN** Safari has two documents — one with `.submit`, one without
- **AND** user runs `safari-browser click --document 2 ".submit"`
- **AND** document 2 does not contain `.submit`
- **THEN** the CLI SHALL exit with non-zero status and stderr SHALL contain `Element not found: .submit`
- **AND** SHALL NOT click `.submit` in document 1

#### Scenario: Scroll honors targeting

- **WHEN** user runs `safari-browser scroll down --url plaud 200`
- **THEN** only the document whose URL contains `plaud` SHALL scroll
- **AND** other documents SHALL remain at their current scroll position

#### Scenario: Fast read-path bypasses modal block

- **WHEN** Safari's front window has an open modal file dialog sheet
- **AND** user runs `safari-browser click "button" --document 2`
- **THEN** the click SHALL execute inside document 2 within the process timeout
- **AND** SHALL NOT hang on the front window's modal

<!-- @trace
source: multi-document-targeting
updated: 2026-04-13
code:
-->

---
### Requirement: A command that acts on the page fails when the page says nothing

Safari answers nothing for code that throws and for a tab that runs no script, as one that is still loading. So an answer of nothing SHALL NOT count as a success (#569). A command that acts on the page through its code SHALL fail with an error which says that the page gave no answer and that it is not known whether the action was done, and SHALL NOT try again. When `click` with a marker gets no answer to the mark, the error SHALL say that nothing was done, because the click was not sent (tab-ownership-marker, "The click goes to the marked tab"). What the code throws, for a selector that is not valid for one, SHALL be the error of the command, as `JavaScript error: ` and what the page said.

This holds for these commands, a closed list: `click`, `dblclick`, `fill`, `type`, `select`, `check`, `uncheck`, `focus`, `hover`, `highlight`, `scrollintoview`, `drag`, `scroll`, `press`, `mouse` with each of its subcommands, `set media`, `storage local` and `storage session` with `set`, `remove` and `clear`, `cookies` with `set` and `clear`, and `console` and `errors` with `--start` and `--clear`. It holds for a step of `exec` with one of these commands too, whoever runs the step. It does not hold for `back`, `forward` and `reload`, which leave the page, and for `find`.

A selector that is valid and matches nothing is the error about an element that was not found, as before.

#### Scenario: The page says nothing

- **WHEN** a command of the list runs and the page does not say that the action was done
- **THEN** the command fails

##### Example: a page that is still loading

- **GIVEN** a tab that runs no script yet
- **WHEN** a command of the list runs on it, `click "#x"` for one
- **THEN** the error says that the page gave no answer, so it is not known whether this was done
- **AND** the code was sent once

##### Example: a selector that is not valid

- **WHEN** `click "a["` runs, or another command that takes a selector, of this list or of that in "An empty value is told from no answer" of `page-info`
- **THEN** the error is `JavaScript error: SyntaxError: ` and what the page says about the selector, and nothing is printed

##### Example: what the page throws

- **WHEN** `storage local set k v` runs and the storage is full
- **THEN** the error has what the page threw
- **AND** the same holds for `mouse move 500 2` where no element is

##### Example: a step of a script

- **WHEN** a step `click`, `fill`, `type`, `press` or `storage local set` of `exec` runs in the daemon, on a tab that runs no script yet
- **THEN** the step fails with that error
