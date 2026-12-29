## Why

The specification of the playbooks knows one kind of name, `safari-<site>-<action>`. A playbook for filling in forms has no site: the same steps are needed on Google Forms and on the form of an institution (#290). The maintainer decided on 2026-12-24 to rename the Google Forms playbook to `forms-fill` and to widen it to ordinary HTML forms. The plugin stays in its own repository.

## What Changes

- A playbook about a kind of page that many sites have is named `<kind>-<action>`. The list of these playbooks is closed, and `forms-fill` is the only one.
- The main skill describes both patterns.
- A playbook for forms leaves CAPTCHAs, and the sending that belongs to them, to the user.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `playbook-skills`: names of playbooks for a kind of page, and what the one for forms leaves to the user

## Impact

- Affected specs: playbook-skills
- Affected code:
  - Modified: CLAUDE.md
  - New: (none)
  - Removed: (none)
