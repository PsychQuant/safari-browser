## MODIFIED Requirements

### Requirement: Playbook skill directory naming

Each playbook SHALL be a Claude Code skill living in `psychquant-claude-plugins/plugins/safari-browser/skills/` as a sibling of the main `safari-browser` skill. The directory name of a playbook about one site SHALL follow the pattern `safari-<site>-<action>`, where `<site>` is the lowercase kebab-case fragment of the target website's domain and `<action>` is a lowercase verb describing the operation.

A playbook about a kind of page that many sites have, whose steps do not depend on the site, SHALL be named `<kind>-<action>`, where `<kind>` is a lowercase plural noun (#290). These playbooks are a closed list, not to be extended by similarity; another one needs a change of this specification. The list is: `forms-fill`. Such a name needs no `safari-` prefix, because a skill of a plugin is also known by the name of the plugin (`safari-browser:forms-fill`) and its description names its backend.

No executable check: the skills are in the plugin repository, and its tests hold the names there.

#### Scenario: A playbook for a kind of page

- **WHEN** a contributor submits a playbook without the `safari-` prefix
- **THEN** reviewers SHALL accept the name only if the list above has it

The names that follow show it:

| Directory | Accepted |
| --------- | -------- |
| `forms-fill` | yes, on the list |
| `safari-plaud-upload` | yes, one site |
| `tables-export` | no, not on the list |
| `plaud-upload` | no, one site without the prefix |

#### Scenario: Valid playbook directory name

- **WHEN** a contributor creates a playbook for uploading audio to Plaud
- **THEN** the directory is `plugins/safari-browser/skills/safari-plaud-upload/` containing `SKILL.md`

#### Scenario: Invalid playbook directory name is rejected

- **WHEN** a contributor submits a playbook in `plugins/safari-browser/skills/plaud-upload/` (missing `safari-` prefix)
- **THEN** reviewers SHALL reject the contribution and request renaming to `safari-plaud-upload/`

#### Scenario: Nested directory layout is forbidden

- **WHEN** a contributor places a playbook at `plugins/safari-browser/skills/plaud/upload/SKILL.md`
- **THEN** Claude Code's skill loader MUST NOT discover it, and reviewers SHALL reject the contribution

### Requirement: Main safari-browser skill references playbooks

The main `psychquant-claude-plugins/plugins/safari-browser/skills/safari-browser/SKILL.md` SHALL include a `## Playbooks` section that: (a) describes the `safari-<site>-<action>` and `<kind>-<action>` naming convention in one sentence, (b) lists the current playbook names, and (c) documents the user-local override path at `~/.claude/skills/safari-<site>-<action>/SKILL.md`.

No executable check: the skills are in the plugin repository, and a reader checks this section.

#### Scenario: Main skill exposes playbook entry point

- **WHEN** a user reads the main `safari-browser` skill
- **THEN** the `## Playbooks` section is visible near the end of the document and contains the naming convention, seed list, and override path

#### Scenario: Main skill does not duplicate the full convention

- **WHEN** a reviewer compares the main skill's `## Playbooks` section with `openspec/specs/playbook-skills/spec.md`
- **THEN** the main skill contains only the summary described above; the full convention lives in the spec

## ADDED Requirements

### Requirement: The playbook for forms

The playbook `forms-fill` SHALL have steps of its own for Google Forms and for an ordinary HTML form, because a choice is made, read back and confirmed in different ways (#290). For each answer it SHALL read the value back from the page. A CAPTCHA, or another check that a person is there, SHALL be left to the user together with the sending that it belongs to, also when the code stands on the page as text.

No executable check: the skills are in the plugin repository, where `tests/safari-browser/test_guidance.py` checks the two sets of steps and that the CAPTCHA comes before the filling in.

#### Scenario: A form with a CAPTCHA

- **WHEN** the form has a field for a CAPTCHA
- **THEN** the playbook fills in and checks the other fields, and hands that field and the button to the user

Who does what:

| Part of the form | Done by |
| ---------------- | ------- |
| name, session, country | the playbook, each read back |
| the code that the page shows as text | the user |
| the button of a form with such a code | the user |
| the button of a form without one | the playbook, if the request authorizes the sending |
