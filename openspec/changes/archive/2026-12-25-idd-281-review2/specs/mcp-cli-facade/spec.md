## MODIFIED Requirements

### Requirement: Stdio protocol
The server SHALL support modern 2026-07-28 request metadata and legacy 2025-06-18/2025-11-25 initialization. It SHALL implement discover, ping, tools/list pagination and tools/call, preserve result/error framing, and reject malformed requests without executing commands. Only one tool invocation SHALL execute at a time; cancellation and discovery SHALL remain responsive. Cancelled requests SHALL receive no subsequent response; EOF SHALL clean up in-flight and idle workers. stdout SHALL contain only MCP JSON-RPC messages. `serverInfo` SHALL name `safari-browser` and the version of the build that the server runs, as its `--version` prints it (#281). When the file of the program is replaced, a server that runs goes on naming its own build until it is restarted.

#### Scenario: Both protocol eras
- **WHEN** a modern client supplies per-request version/capabilities or a legacy client completes initialization
- **THEN** each receives the catalog and tool results according to its supported revision; missing modern metadata or unsupported versions produce explicit protocol errors.

#### Scenario: The version of the server
- **WHEN** a client asks who the server is
- **THEN** it gets the version of the build that runs.

##### Example: both protocol eras name the build
- **GIVEN** a build stamped `v2.10.0`
- **WHEN** a modern client sends `server/discover`, or a legacy client sends `initialize`
- **THEN** `serverInfo` is `{"name": "safari-browser", "version": "v2.10.0"}`

##### Example: the server that is started
- **GIVEN** a program and what it prints for `safari-browser --version`
- **WHEN** `safari-browser mcp` of the same program is asked in both ways
- **THEN** the version in `serverInfo` is that text

#### Scenario: CLI diagnostics
- **WHEN** the command writes stdout/stderr or exits nonzero
- **THEN** the MCP result preserves separate encoded streams and exit status, presents stderr before data, and distinguishes command failure from a successful empty result.
