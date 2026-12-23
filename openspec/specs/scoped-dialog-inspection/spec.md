# scoped-dialog-inspection Specification

## Purpose

Allow explicit native dialog inspection and dismissal within one stable Safari window without traversing unrelated windows. Preserve complete evidence and named-button safeguards within that scope.

## Requirements

### Requirement: Stable scoped inspection
Dialog list and dismiss SHALL accept a positive `--window-id`. Paired dismissal expectations SHALL select the same scope; conflicting IDs SHALL fail validation. The scanner SHALL completely enumerate bounded unique positive window IDs before traversing only the selected window. Missing, duplicate, unreadable or changed target identity SHALL remain incomplete. It SHALL NOT fall back to another window or a positional index.

#### Scenario: Unrelated window traversal fails
- **WHEN** window 42 has a complete native confirm and window 99 has unreadable descendants or an unrelated AXDialog
- **THEN** inspection scoped to 42 returns its dialog without reading window 99 descendants
- **AND** an unscoped incomplete or ambiguous scan still refuses dismissal

##### Example: the other window cannot be read

- **GIVEN** window 42 with a confirm that has "Cancel" and "Continue", and window 99 whose tree cannot be read
- **WHEN** the scan is confined to window 42
- **THEN** it is complete and has that one confirm, and a scan of all windows is incomplete

#### Scenario: Target identity cannot be established
- **WHEN** enumeration is truncated, an ID cannot be read, IDs are duplicated, or target 42 disappears or changes identity
- **THEN** no decision or press is authorized

##### Example: identities that are refused

| Windows | `--window-id` | Result |
| ------- | ------------- | ------ |
| 42 and 99 | 777 | incomplete |
| 42 and 42 | 42 | incomplete |
| 42 and one without an id | 42 | incomplete |
| 42, and 99 when it is asked again | 42 | incomplete |

---
### Requirement: Complete target evidence
Scoped inspection SHALL preserve native-dialog classification, WebArea exclusion, traversal limits, multiple-candidate refusal, and complete message/button details. Exhausted time or node budgets SHALL NOT authorize pressing an already discovered candidate.

#### Scenario: Target remains incomplete
- **WHEN** window 42 has one known dialog but another branch cannot be read
- **THEN** dismiss refuses without invoking a decision or AXPress

#### Scenario: Multiple dialogs in the target
- **WHEN** two native candidates exist in window 42, including nested candidates
- **THEN** scoped dismissal refuses as ambiguous

##### Example: a sheet next to a dialog

- **GIVEN** window 42 with a confirm that says "Source Body", and a sheet without text
- **WHEN** the scan is confined to window 42
- **THEN** it reports both, and nothing is pressed

---
### Requirement: Scoped reporting and handoff
Listing and post-press reporting SHALL identify an explicitly selected scope. Incomplete and no-candidate diagnostics SHALL explain the native AX visibility boundary and human handoff when a visible dialog remains. They SHALL NOT recommend repeated identical inspection or replaying the page action as recovery.

#### Scenario: Visible but unexposed card
- **WHEN** Safari displays a card that the supported native AX traversal cannot identify
- **THEN** the command reports its inspection limitation and directs manual handling rather than guessing a button

##### Example: the message of an incomplete inspection

- **GIVEN** an inspection that is incomplete
- **WHEN** its error is printed
- **THEN** it names `--window-id` and handling the dialog manually, and does not say to run `dialog list` again
