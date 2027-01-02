## MODIFIED Requirements

### Requirement: --tab alias deprecation

The existing `--tab N` flag, which currently aliases to `--document N` (selecting the Nth document in the document collection), SHALL emit a stderr deprecation warning on every invocation when used. The warning text SHALL indicate that the flag will be removed in a later major version (v3.0.0 still has it) and suggest the replacement: use `--document N` to preserve current semantics, or `--tab-in-window N --window M` for window-scoped tab addressing.

When the daemon runs a whole script (`script-exec`, "Daemon-routed execution when available"), its answer SHALL have the warning for an exec-level `--tab N` once for the request, not once for each step that uses that target.

The flag SHALL continue to accept its current semantics during the deprecation period to preserve script compatibility.

#### Scenario: --tab emits deprecation warning

- **WHEN** user runs `safari-browser get url --tab 2`
- **THEN** stderr SHALL contain a deprecation warning mentioning the removal in a later major version, `--document`, and `--tab-in-window` as replacements
- **AND** the command SHALL still resolve `--tab 2` to the 2nd document and execute normally

#### Scenario: --tab warning does not pollute stdout

- **WHEN** a script parses stdout from `safari-browser get url --tab 2`
- **THEN** stdout SHALL contain only the URL value, not the deprecation warning
- **AND** the warning SHALL appear only on stderr

#### Scenario: exec --tab in the daemon

- **WHEN** `exec --tab N` sends a script to the daemon
- **THEN** the answer of the daemon SHALL have one warning, whatever number of steps use the target

##### Example: three steps

| Flags of `exec` | Steps | Warnings in the answer |
| --------------- | ----- | ---------------------- |
| `--tab 2` | three times `get url` | 1 |
| `--document 2` | three times `get url` | 0 |
