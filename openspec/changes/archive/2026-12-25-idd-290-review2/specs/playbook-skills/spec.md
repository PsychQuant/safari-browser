## MODIFIED Requirements

### Requirement: User-local playbook override via native Claude Code mechanism

A user SHALL be able to place a personal playbook at `~/.claude/skills/safari-<site>-<action>/SKILL.md` that conforms to the same naming, frontmatter, and structure requirements as plugin-hosted playbooks. One about a kind of page can be named `<kind>-<action>`; the closed list of these names is for the plugin (#290). The system SHALL NOT implement any custom override, merging, or precedence logic beyond what Claude Code natively provides.

No executable check: a personal playbook is in neither repository, and Claude Code's skill loader decides what is loaded. The sentence about `<kind>-<action>` only says what a user is free to do.

#### Scenario: User creates a private playbook for an internal site

- **WHEN** a user writes `~/.claude/skills/safari-internal-wiki-login/SKILL.md` for a company-internal wiki not present in the plugin
- **THEN** Claude Code auto-surfaces it when the user asks about logging into the internal wiki, without any change to the plugin

#### Scenario: User and plugin playbooks share a name

- **WHEN** both `~/.claude/skills/safari-plaud-upload/SKILL.md` and the plugin's `safari-plaud-upload` skill exist
- **THEN** Claude Code's native skill loading selects one based on its built-in rules (description relevance, load order); this specification does not impose a custom precedence
