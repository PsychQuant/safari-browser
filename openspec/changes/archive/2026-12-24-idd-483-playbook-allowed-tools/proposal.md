## Why

The specification of the playbooks required `Bash(safari-browser:*)` and `Bash(safari-browser *)` in `allowed-tools`, and allowed more rules such as `Bash(curl:*)`. PsychQuant/psychquant-claude-plugins#147 took these rules out of the playbooks, because they let `js`, `exec` and the subcommands that write files run without asking the user. Its test refuses them now, so a playbook written to the specification fails there.

## What Changes

- A playbook has one Bash rule for each `safari-browser` subcommand that it uses.
- No rule matches the subcommands that are there to run a script, write a file, or change something other than a page, so a playbook does not pre-approve them.
- There is no other Bash rule. The scenario that allowed more of them is replaced.

## Non-Goals

- The playbooks and their writing guide are in the plugin repository and already follow these rules.
- `wait --js` also runs a script, and `wait` stays pre-approved as in the plugin repository.
- `claude-plugin` still asks for `Bash(safari-browser:*)` in the main skill. It is not part of #483.

## Impact

- A playbook of a user's own in `~/.claude/skills/` follows the same requirement, so it has no other Bash rule either.
- Affected specs: playbook-skills
- Affected code: none
