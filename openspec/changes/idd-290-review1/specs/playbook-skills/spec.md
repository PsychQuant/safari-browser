## MODIFIED Requirements

### Requirement: Playbook skill directory naming

Each playbook SHALL be a Claude Code skill living in `psychquant-claude-plugins/plugins/safari-browser/skills/` as a sibling of the main `safari-browser` skill. The directory name of a playbook about one site SHALL follow the pattern `safari-<site>-<action>`, where `<site>` is the lowercase kebab-case fragment of the target website's domain and `<action>` is a lowercase verb describing the operation.

A playbook about a kind of page that many sites have SHALL be named `<kind>-<action>`, where `<kind>` is a lowercase plural noun (#290). Its steps are for any site that has such a page; where one service needs steps of its own, the playbook has them beside the others. These playbooks are a closed list, not to be extended by similarity; another one needs a change of this specification. The list is: `forms-fill`. Such a name needs no `safari-` prefix, because a skill of a plugin is also known by the name of the plugin (`safari-browser:forms-fill`) and its description names its backend.

No executable check: the skills are not in this repository. In the plugin repository, `test_each_playbook_has_a_name_that_the_convention_has` of `tests/safari-browser/test_guidance.py` fails for a name that is neither of the first pattern nor on the list.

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

### Requirement: User-local playbook override via native Claude Code mechanism

A user SHALL be able to place a personal playbook at `~/.claude/skills/safari-<site>-<action>/SKILL.md` that conforms to the same naming, frontmatter, and structure requirements as plugin-hosted playbooks. One about a kind of page can be named `<kind>-<action>`; the closed list of these names is for the plugin (#290). The system SHALL NOT implement any custom override, merging, or precedence logic beyond what Claude Code natively provides.

#### Scenario: User creates a private playbook for an internal site

- **WHEN** a user writes `~/.claude/skills/safari-internal-wiki-login/SKILL.md` for a company-internal wiki not present in the plugin
- **THEN** Claude Code auto-surfaces it when the user asks about logging into the internal wiki, without any change to the plugin

#### Scenario: User and plugin playbooks share a name

- **WHEN** both `~/.claude/skills/safari-plaud-upload/SKILL.md` and the plugin's `safari-plaud-upload` skill exist
- **THEN** Claude Code's native skill loading selects one based on its built-in rules (description relevance, load order); this specification does not impose a custom precedence

### Requirement: Main safari-browser skill references playbooks

The main `psychquant-claude-plugins/plugins/safari-browser/skills/safari-browser/SKILL.md` SHALL include a `## Playbooks` section that: (a) describes the `safari-<site>-<action>` and `<kind>-<action>` naming convention in one sentence, (b) lists the current playbook names, and (c) documents the user-local override path at `~/.claude/skills/safari-<site>-<action>/SKILL.md`.

No executable check: the skills are not in this repository. In the plugin repository, `test_the_main_skill_lists_every_playbook` of `tests/safari-browser/test_guidance.py` checks the two patterns, the name of every playbook and the override path.

#### Scenario: Main skill exposes playbook entry point

- **WHEN** a user reads the main `safari-browser` skill
- **THEN** the `## Playbooks` section is visible near the end of the document and contains the naming convention, the name of every current playbook, and the override path

#### Scenario: Main skill does not duplicate the full convention

- **WHEN** a reviewer compares the main skill's `## Playbooks` section with `openspec/specs/playbook-skills/spec.md`
- **THEN** the main skill contains only the summary described above; the full convention lives in the spec

### Requirement: The playbook for forms

The playbook `forms-fill` SHALL have steps of its own for Google Forms and for an ordinary HTML form, because a choice is made, read back and confirmed in different ways (#290). For each answer it SHALL read the whole value back from the field itself; the page snapshot shows no text of a paragraph question and only the beginning of a long answer. It SHALL look for a CAPTCHA in the HTML of the form and by a count of elements that belong to one, because the snapshot prints no names, pictures or frames. After sending, it SHALL read the result in the tab that has it, named by its window and its position there, and not in whichever tab the window shows. A CAPTCHA, or another check that a person is there, SHALL be left to the user together with the sending that it belongs to, also when the code stands on the page as text.

No executable check: the skills are in the plugin repository, where `test_the_form_playbook_covers_both_kinds_and_leaves_captchas_to_the_user` of `tests/safari-browser/test_guidance.py` checks the two sets of steps, the command that reads each answer back, how a CAPTCHA is looked for before the filling in, that the field and the button are handed over together, and which tab the result is read in.

#### Scenario: A form with a CAPTCHA

- **WHEN** the form has a field for a CAPTCHA
- **THEN** the playbook fills in and checks the other fields, and hands that field and the button to the user

Who does what:

| Part of the form | Done by |
| ---------------- | ------- |
| name, session, country | the playbook, each read back |
| the code that the page shows as text | the user |
| a check in a frame, or a field that only its name in the HTML tells to be one | the user |
| the button of a form with such a code | the user |
| the button of a form without one | the playbook, if the request authorizes the sending |
