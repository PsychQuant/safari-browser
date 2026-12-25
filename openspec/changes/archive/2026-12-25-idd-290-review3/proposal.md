## Why

The second review of #290 found that the playbook looked for a CAPTCHA only in ordinary forms, that four sentences and the selectors of the commands that read an answer back were held by no test, and that the requirement asked for a way to name the tab that the playbook uses for ordinary forms only.

## What Changes

- Both kinds of forms have the same search for a CAPTCHA before the button that sends them.
- The tab of the answer is named by window and position for an ordinary form, and by the form ID for a Google Form. The text of the answer is read as well.
- A control for which no way is known is left to the user.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `playbook-skills`: the search for a CAPTCHA in both kinds of forms, and the tab that the result is read in

## Impact

- Affected specs: playbook-skills
- Affected code:
  - Modified: CLAUDE.md
  - New: (none)
  - Removed: (none)
