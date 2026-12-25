## Why

The first review of #290 found that the playbook could miss a CAPTCHA, because the page snapshot shows no names, pictures or frames; that it could not read back a long answer; and that it read the result in the tab the window shows. Two requirements said that the plugin tests hold what they did not hold.

## What Changes

- The requirement for the playbook says how a CAPTCHA is looked for, where an answer is read back and in which tab the result is.
- The three requirements name the test of the plugin repository that checks them.
- The purpose, the override path and the scenario cover both patterns of a name.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `playbook-skills`: how the playbook for forms reads the page, and which tests of the plugin hold the convention

## Impact

- Affected specs: playbook-skills
- Affected code:
  - Modified: CLAUDE.md, openspec/specs/playbook-skills/spec.md (its purpose)
  - New: (none)
  - Removed: (none)
