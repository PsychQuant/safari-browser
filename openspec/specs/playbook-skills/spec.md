# playbook-skills Specification

## Purpose

Define the naming convention, frontmatter schema, and discovery contract for **playbook skills** that extend the main `safari-browser` skill with domain knowledge (e.g., "how to upload audio to Plaud via Safari", "how to star a GitHub repo when logged in vs logged out"). Most are about one site; a few are about a kind of page that many sites have, such as a form.

Playbook skills are siblings of the main `safari-browser` skill inside the same plugin (or `~/.claude/skills/` for user-local overrides) and follow the naming pattern `safari-<site>-<action>`, or `<kind>-<action>` for a kind of page, so Claude Code's native skill loader auto-surfaces them on organic natural-language intent. This capability codifies the convention as normative requirements; the main `safari-browser` skill serves as the default playbook-free fallback, and each playbook skill narrows scope to one flow, on a single site or on one kind of page.

Design context: originally proposed as `domain-skills-structure` (inspired by `browser-use/browser-harness`'s `domain-skills/<site>/*.md` layout) under tracking issue #32 Wave 1 G1; renamed during propose phase to `playbook-skills-convention` to emphasize the convention nature rather than a directory structure. During apply, the `description` constraint was relaxed from "single sentence" to "≤200 chars with optional trigger/use-case phrases" to match Claude Code community conventions — see Requirement: Frontmatter contract below for the normative statement.

## Requirements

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


<!-- @trace
source: playbook-skills-convention
updated: 2026-04-21
code:
-->

---
### Requirement: Playbook skill frontmatter

Each playbook `SKILL.md` SHALL begin with YAML frontmatter containing at minimum these keys: `name`, `description`, and `allowed-tools`. Frontmatter SHALL also accept the optional keys `backend` and `backend_reason` defined below. Keys outside this enumerated set SHALL NOT appear in playbook frontmatter.

The `name` value MUST match the enclosing directory name exactly.

The `description` value MUST NOT exceed 200 characters. The disambiguation requirement on `description` is conditional on `backend`:

- When `backend` is `safari`, omitted (defaulting to `safari`), or an array whose only entry is `safari`, the description MUST mention "Safari" explicitly.
- When `backend` is `chrome`, or an array whose only entry is `chrome`, the description MUST mention "Chrome" explicitly.
- When `backend` is `playwright`, or an array whose only entry is `playwright`, the description MUST mention "Playwright" explicitly.
- When `backend` is `any`, or an array with more than one entry, the description MUST contain a generic browser-automation disambiguator phrase such as "browser automation", "via browser", or "browser-driven".

The `description` MAY contain trigger phrases or use-case phrases after the initial action clause.

The `allowed-tools` value SHALL include the tool invocations required by the playbook's declared backend, except the Bash commands that this requirement does not pre-approve. A rule in `allowed-tools` lets Claude run a command without asking the user, so the Bash rules SHALL be as follows:

- There SHALL be one rule `Bash(safari-browser <subcommand> *)` for each `safari-browser` subcommand that the playbook uses, in any section of its body, apart from those in the next item. `<subcommand>` MAY name a nested subcommand, as in `dialog list`.
- No rule SHALL match `js`, `exec`, `screenshot`, `save-image`, `save-pdf`, `pdf`, `pdf-cache get`, `self-update`, `setup`, `daemon` or `mcp`. Each of them is there to run a script, to write a file, or to change or run something outside Safari. This rules out `Bash(safari-browser:*)` and `Bash(safari-browser *)`, which match every subcommand, and `Bash(safari-browser pdf-cache *)`, which also matches `pdf-cache get`. A subcommand that is added later for such a purpose SHALL be treated in the same way.
- Whatever the `backend`, there SHALL be no other Bash rule.

A playbook MAY use a command that has no rule. Such a command is not pre-approved: Claude Code decides as it does without the playbook, and asks the user unless their settings or permission mode, or its own list of read-only commands, let it run.

The optional `backend` value SHALL be either a single string or an array of strings drawn from the closed set `safari`, `chrome`, `playwright`, `any`. When provided as an array, the order SHALL indicate preference, with the first entry being the most preferred backend. When `backend` is omitted, the playbook SHALL be interpreted exactly as if `backend: safari` had been declared (backward-compatibility default).

The optional `backend_reason` value SHALL be a human-readable string explaining why the declared backend is required (for example, authenticated Apple session, anti-detection requirement, cross-OS compatibility). The `backend_reason` value is informational and SHALL NOT affect skill loading or routing.

#### Scenario: Well-formed playbook frontmatter with default backend

- **WHEN** a playbook `safari-plaud-upload/SKILL.md` declares `name: safari-plaud-upload`, a description mentioning "Safari" and "Plaud upload", an `allowed-tools` list with one rule for each subcommand that it uses, and omits the `backend` key
- **THEN** Claude Code loads the skill, treats it as `backend: safari` by default, and auto-surfaces it when the user asks about uploading to Plaud

##### Example: the rules of a playbook that uses five subcommands

- **GIVEN** `safari-plaud-upload` uses `get`, `snapshot`, `click`, `upload` and `wait`
- **WHEN** its frontmatter is written
- **THEN** `allowed-tools` is `Bash(safari-browser get *)`, `Bash(safari-browser snapshot *)`, `Bash(safari-browser click *)`, `Bash(safari-browser upload *)` and `Bash(safari-browser wait *)`

#### Scenario: Frontmatter name mismatch is a defect

- **WHEN** a playbook `safari-plaud-upload/SKILL.md` declares `name: plaud-upload` (missing prefix)
- **THEN** the skill is invalid and MUST be corrected before the playbook is accepted

#### Scenario: Description without backend-appropriate disambiguator is a defect

- **WHEN** a playbook declares `backend: safari` but its description does not contain the word "Safari", or declares `backend: chrome` but does not contain "Chrome", or declares `backend: [safari, chrome]` but contains neither a generic browser-automation phrase nor both backend names
- **THEN** the playbook is invalid and MUST be corrected before acceptance

##### Example: backend-to-description disambiguator matrix

| `backend` value         | description MUST contain                                              |
| ----------------------- | --------------------------------------------------------------------- |
| omitted                 | "Safari"                                                              |
| `safari`                | "Safari"                                                              |
| `chrome`                | "Chrome"                                                              |
| `playwright`            | "Playwright"                                                          |
| `[safari]`              | "Safari"                                                              |
| `[chrome]`              | "Chrome"                                                              |
| `[safari, chrome]`      | "browser automation" / "via browser" / "browser-driven" (any of)      |
| `any`                   | "browser automation" / "via browser" / "browser-driven" (any of)      |

#### Scenario: A command that is not pre-approved has no rule

- **WHEN** a playbook uses one of the subcommands that no rule may match, or a program other than `safari-browser`
- **THEN** `allowed-tools` has no rule for that command, so the playbook does not pre-approve it

##### Example: rules that are accepted and rules that are defects

| Rule                                    | Result   | Reason                                              |
| --------------------------------------- | -------- | --------------------------------------------------- |
| `Bash(safari-browser get *)`            | accepted | names one subcommand                                |
| `Bash(safari-browser dialog list *)`    | accepted | names one nested subcommand                         |
| `Bash(safari-browser pdf-cache list *)` | accepted | does not match `pdf-cache get`                      |
| `Bash(safari-browser:*)`                | defect   | matches every subcommand                            |
| `Bash(safari-browser *)`                | defect   | matches every subcommand                            |
| `Bash(safari-browser pdf-cache *)`      | defect   | also matches `pdf-cache get`                        |
| `Bash(safari-browser js *)`             | defect   | `js` runs a script                                  |
| `Bash(curl:*)`                          | defect   | is a rule for a program other than `safari-browser` |

#### Scenario: Backend omitted defaults to safari

- **WHEN** a playbook's frontmatter has no `backend` key
- **THEN** every requirement that references `backend` SHALL evaluate the playbook as if `backend: safari` were declared, including the description disambiguation and `allowed-tools` rules

#### Scenario: Backend declared as a single string

- **WHEN** a playbook declares `backend: chrome`
- **THEN** the playbook is valid provided its description mentions "Chrome" and its `allowed-tools` includes the Chrome-backend tool invocations required by its steps; its Bash rules follow the same limits as those of any other playbook

#### Scenario: Backend declared as a preference list

- **WHEN** a playbook declares `backend: [safari, chrome]`
- **THEN** the playbook is valid provided its description contains a generic browser-automation disambiguator, and the harness SHALL interpret `safari` as the preferred backend and `chrome` as the acceptable fallback

#### Scenario: Invalid backend value is rejected

- **WHEN** a playbook declares `backend: firefox`, `backend: webdriver`, `backend: selenium`, or any value outside the closed set `{safari, chrome, playwright, any}`
- **THEN** the playbook is invalid and MUST be corrected before acceptance

#### Scenario: backend_reason is optional and informational

- **WHEN** a playbook declares `backend: safari` together with `backend_reason: "Apple Keychain session and anti-detection requirement"`
- **THEN** the playbook is valid, and the `backend_reason` value is preserved as documentation without affecting skill loading, routing, or auto-surfacing behavior

---
### Requirement: Playbook SKILL.md body structure

Each playbook `SKILL.md` body SHALL contain six sections in the following fixed order, each introduced by a level-2 heading: `## When to use`, `## Preconditions`, `## Steps`, `## Error handling`, `## Verification`, `## Gotchas`.

#### Scenario: Complete playbook body

- **WHEN** a reviewer reads `safari-plaud-upload/SKILL.md`
- **THEN** the six headings appear in the specified order and each contains non-empty content

#### Scenario: Missing section fails review

- **WHEN** a playbook omits `## Verification` or places `## Steps` before `## Preconditions`
- **THEN** the playbook MUST be corrected before acceptance


<!-- @trace
source: playbook-skills-convention
updated: 2026-04-21
code:
-->

---
### Requirement: Seed playbook skills exist

The `psychquant-claude-plugins/plugins/safari-browser/skills/` directory SHALL contain at least two seed playbook skills that conform to all playbook naming, frontmatter, and structure requirements. The initial seeds SHALL be `safari-plaud-upload` and `safari-github-star`.

#### Scenario: Seeds are present after change applied

- **WHEN** the change `playbook-skills-convention` is archived and the plugin is published
- **THEN** `skills/safari-plaud-upload/SKILL.md` and `skills/safari-github-star/SKILL.md` exist and pass all convention requirements

#### Scenario: Seeds are generalized, not personal

- **WHEN** a new user with no prior account configuration installs the plugin and follows the seed playbook
- **THEN** the playbook either succeeds using only documented preconditions, or it fails with a Preconditions-section error the user can resolve without reading the playbook author's mind


<!-- @trace
source: playbook-skills-convention
updated: 2026-04-21
code:
-->

---
### Requirement: User-local playbook override via native Claude Code mechanism

A user SHALL be able to place a personal playbook at `~/.claude/skills/safari-<site>-<action>/SKILL.md` that conforms to the same naming, frontmatter, and structure requirements as plugin-hosted playbooks. One about a kind of page can be named `<kind>-<action>`; the closed list of these names is for the plugin (#290). The system SHALL NOT implement any custom override, merging, or precedence logic beyond what Claude Code natively provides.

No executable check: a personal playbook is in neither repository, and Claude Code's skill loader decides what is loaded. The sentence about `<kind>-<action>` only says what a user is free to do.

#### Scenario: User creates a private playbook for an internal site

- **WHEN** a user writes `~/.claude/skills/safari-internal-wiki-login/SKILL.md` for a company-internal wiki not present in the plugin
- **THEN** Claude Code auto-surfaces it when the user asks about logging into the internal wiki, without any change to the plugin

#### Scenario: User and plugin playbooks share a name

- **WHEN** both `~/.claude/skills/safari-plaud-upload/SKILL.md` and the plugin's `safari-plaud-upload` skill exist
- **THEN** Claude Code's native skill loading selects one based on its built-in rules (description relevance, load order); this specification does not impose a custom precedence


<!-- @trace
source: playbook-skills-convention
updated: 2026-04-21
code:
-->

---
### Requirement: Main safari-browser skill references playbooks

The main `psychquant-claude-plugins/plugins/safari-browser/skills/safari-browser/SKILL.md` SHALL include a `## Playbooks` section that: (a) describes the `safari-<site>-<action>` and `<kind>-<action>` naming convention in one sentence, (b) lists the current playbook names, and (c) documents the user-local override path at `~/.claude/skills/safari-<site>-<action>/SKILL.md`.

No executable check: the skills are not in this repository. In the plugin repository, `test_the_main_skill_lists_every_playbook` of `tests/safari-browser/test_guidance.py` checks the two patterns, the name of every playbook and the override path.

#### Scenario: Main skill exposes playbook entry point

- **WHEN** a user reads the main `safari-browser` skill
- **THEN** the `## Playbooks` section is visible near the end of the document and contains the naming convention, the name of every current playbook, and the override path

#### Scenario: Main skill does not duplicate the full convention

- **WHEN** a reviewer compares the main skill's `## Playbooks` section with `openspec/specs/playbook-skills/spec.md`
- **THEN** the main skill contains only the summary described above; the full convention lives in the spec


<!-- @trace
source: playbook-skills-convention
updated: 2026-04-21
code:
-->

---
### Requirement: The playbook for forms

The playbook `forms-fill` SHALL have steps of its own for Google Forms and for an ordinary HTML form, because a choice is made, read back and confirmed in different ways (#290). For each answer it SHALL read the whole value back from the field itself; the page snapshot shows no text of a paragraph question and only the beginning of a long answer. In both kinds of forms it SHALL look for a CAPTCHA before the form is sent, in the HTML of the form and by a count of elements that belong to one, because the snapshot prints no names, pictures or frames. After sending, it SHALL read the result in the tab that has it, and not in whichever tab the window shows: for an ordinary form that tab is named by its window and its position there, because the answer often has another address, and the text of the page is read too, because the snapshot leaves out a text of 200 characters and more; a Google Form keeps the form ID in its address and is named by that. A control for which no way is known, such as a dropdown of Google Forms, SHALL be left to the user. A CAPTCHA, or another check that a person is there, SHALL be left to the user together with the sending that it belongs to, also when the code stands on the page as text.

No executable check: the skills are in the plugin repository, where `test_the_form_playbook_covers_both_kinds_and_leaves_captchas_to_the_user` of `tests/safari-browser/test_guidance.py` checks the two sets of steps, how a CAPTCHA is looked for before the filling in, that the field and the button are handed over together, and which tab the result is read in; `test_the_form_playbook_leaves_to_the_user_what_is_theirs` checks that both kinds of forms have the same search for a CAPTCHA before the button; and `test_an_answer_is_read_back_from_the_field_that_it_went_into` checks the command that reads each answer back.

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
