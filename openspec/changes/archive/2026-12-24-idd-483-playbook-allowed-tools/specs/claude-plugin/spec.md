## MODIFIED Requirements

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
