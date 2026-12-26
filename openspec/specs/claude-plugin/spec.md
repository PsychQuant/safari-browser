# claude-plugin Specification

## Purpose

TBD - created by archiving change 'repo-setup-and-plugin'. Update Purpose after archive.

## Requirements

### Requirement: Plugin structure in psychquant-claude-plugins

The system SHALL create a `plugins/safari-browser/` directory in psychquant-claude-plugins with `plugin.json`, skills, and hooks following the existing plugin conventions.

#### Scenario: Plugin directory exists

- **WHEN** user inspects `psychquant-claude-plugins/plugins/safari-browser/`
- **THEN** it contains `plugin.json`, `skills/safari-browser/SKILL.md`, and `hooks/hooks.json` + `hooks/check-cli.sh`


<!-- @trace
source: repo-setup-and-plugin
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
-->

---
### Requirement: SKILL.md teaches CLI usage and routing

The SKILL.md SHALL explain when to use safari-browser vs agent-browser, list all available commands, and provide usage examples.

Its `allowed-tools` SHALL have a rule `Bash(safari-browser <subcommand> *)` for each subcommand that `safari-browser --help` lists, apart from those that the requirement "Playbook skill frontmatter" of `playbook-skills` says no rule may match. Where only some nested subcommands of a listed subcommand may have a rule, there SHALL be a rule for each of those instead, as in `pdf-cache list`. No rule SHALL match one of those, so `Bash(safari-browser:*)` and `Bash(safari-browser *)` SHALL NOT be used. There SHALL be no other Bash rule.

#### Scenario: Claude selects safari-browser for login-required site

- **WHEN** user asks Claude to automate a website that requires login (e.g., Plaud, Elementor)
- **THEN** the skill triggers and Claude uses `safari-browser` commands instead of `agent-browser`

#### Scenario: Claude selects agent-browser for public site in CI

- **WHEN** user needs headless browser automation for a public site
- **THEN** the skill does NOT trigger, allowing agent-browser to be used

#### Scenario: The main skill does not pre-approve every subcommand

- **WHEN** Claude follows the main skill and runs `safari-browser get url` and then `safari-browser js "document.title"`
- **THEN** a rule of the skill pre-approves the first command, and no rule of the skill matches the second

##### Example: a subcommand with one part that is pre-approved

- **GIVEN** `pdf-cache list` only reads, and `pdf-cache get` writes a file
- **WHEN** the frontmatter of the main skill is written
- **THEN** it has `Bash(safari-browser pdf-cache list *)`, and it does not have `Bash(safari-browser pdf-cache *)`


<!-- @trace
source: repo-setup-and-plugin
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
-->

---
### Requirement: SessionStart hook checks CLI availability

The hooks SHALL check if `safari-browser` binary exists at `~/bin/safari-browser` on session start. If missing, it SHALL print instructions to build from source.

#### Scenario: Binary exists

- **WHEN** session starts and `~/bin/safari-browser` exists
- **THEN** hook prints version info (e.g., "✓ safari-browser installed")

#### Scenario: Binary missing

- **WHEN** session starts and `~/bin/safari-browser` does not exist
- **THEN** hook prints "⚠️ safari-browser not found" with build instructions: `cd ~/Developer/safari-browser && make install`

<!-- @trace
source: repo-setup-and-plugin
updated: 2026-03-28
code:
  - README.md
  - Sources/SafariBrowser/SafariBrowser.swift
  - Sources/SafariBrowser/Commands/DblclickCommand.swift
  - Sources/SafariBrowser/Commands/TypeCommand.swift
  - Sources/SafariBrowser/Commands/ScrollIntoViewCommand.swift
  - Sources/SafariBrowser/Commands/SelectCommand.swift
  - Sources/SafariBrowser/Commands/HoverCommand.swift
  - Sources/SafariBrowser/Commands/FocusCommand.swift
  - Sources/SafariBrowser/Commands/UploadCommand.swift
  - Sources/SafariBrowser/SafariBridge.swift
  - Sources/SafariBrowser/Commands/GetCommand.swift
  - Sources/SafariBrowser/Commands/CheckCommand.swift
  - Sources/SafariBrowser/Commands/IsCommand.swift
  - Sources/SafariBrowser/Commands/FillCommand.swift
  - Sources/SafariBrowser/Commands/HighlightCommand.swift
  - Sources/SafariBrowser/Commands/ClickCommand.swift
  - Sources/SafariBrowser/Commands/SnapshotCommand.swift
-->

---
### Requirement: Plugin skills directory hosts main skill plus playbook skills

The `psychquant-claude-plugins/plugins/safari-browser/skills/` directory SHALL be permitted to contain, in addition to the main `safari-browser/` skill, one or more playbook skill directories that conform to the `playbook-skills` capability. Each playbook skill MUST be a sibling of the main skill (flat layout, no nesting).

#### Scenario: Plugin with only main skill

- **WHEN** a release of the plugin contains only `skills/safari-browser/SKILL.md`
- **THEN** the plugin is valid; playbook skills are optional

#### Scenario: Plugin with main skill plus playbooks

- **WHEN** a release of the plugin contains `skills/safari-browser/SKILL.md`, `skills/safari-plaud-upload/SKILL.md`, and `skills/safari-github-star/SKILL.md`
- **THEN** the plugin is valid and all skills are loaded by Claude Code

#### Scenario: Nested playbook layout is invalid

- **WHEN** a release of the plugin contains `skills/playbooks/plaud-upload/SKILL.md` (nested)
- **THEN** the plugin MUST be rejected; playbook skills must live at the same level as the main skill

<!-- @trace
source: playbook-skills-convention
updated: 2026-04-21
code:
-->
