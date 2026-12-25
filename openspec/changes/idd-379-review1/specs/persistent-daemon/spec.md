## MODIFIED Requirements

### Requirement: An error of the daemon reads as it does without it

When a handler of the daemon fails with an error that has a text for people, the daemon SHALL send that text as the `message` of the error, so that the user reads what the command prints without the daemon, advice included (#379). The client SHALL print that text with nothing in front of it. Any other error SHALL be sent as the program describes it. The log SHALL keep the error as the program describes it.

#### Scenario: An error of a handler

- **WHEN** a request fails in the daemon because no tab matches its target
- **THEN** the message is the one of the command without the daemon

##### Example: what the client reads

- **GIVEN** a handler that fails with a document-not-found error for `plaud`, and one that fails with an error of the daemon itself
- **WHEN** the client asks both
- **THEN** the first message is the text that the error has for the user, and the second is `exec.runScript envelope: no steps`
- **AND** what the client prints for each is what the command prints for the same error without the daemon

### Requirement: IPC trust model — filesystem permissions only

The daemon SHALL rely on filesystem permissions as its sole authentication mechanism for incoming requests. Specifically:

1. The daemon SHALL NOT perform any caller-identity check, capability handshake, or secret exchange beyond the OS-enforced filesystem permissions on the socket file defined by the Socket and pid file permissions requirement. The `capabilities` list of the requirement "Daemon announces its capabilities in the handshake" is not such a handshake: it lists daemon features, is not caller authentication and authorizes nothing (safari-browser#379).
2. The daemon MUST NOT expose its IPC interface over TCP, UDP, WebSocket, HTTP, Unix abstract-namespace sockets, or any transport other than the filesystem-backed Unix domain socket.
3. Any future proposal to add network-accessible transports (SSH forwarding, TLS tunnel, etc.) SHALL first require a separate authentication design approved via `/spectra-propose`; the current spec SHALL treat network exposure as out-of-scope and blocking at the implementation level.
4. The client SHALL ask the system for the user at the other end of the socket before it reads or writes a byte, and SHALL NOT talk to one of another user (#379): without `TMPDIR` it looks for the socket in `/tmp`, where anyone can put one. It SHALL then run the command without the daemon, as when there is no socket. This is the system's answer about a process, not a check that the daemon makes of its caller.

#### Scenario: A socket of another user

- **WHEN** the socket that the client finds belongs to a process of another user
- **THEN** the client sends nothing and runs the command without the daemon

##### Example: what the CLI does

- **GIVEN** a live daemon whose user is not the one that the client expects
- **WHEN** the client asks it
- **THEN** the request fails with "the socket belongs to another user" before anything is sent, and the command falls back

##### Example: nothing is sent

- **GIVEN** a socket that greets as a daemon and counts the bytes that it gets
- **WHEN** the client asks it, once as the user of that socket and once as another one
- **THEN** it gets the request the first time, and nothing the second time

#### Scenario: TCP binding attempt rejected

- **WHEN** an operator tries to start the daemon with a hypothetical `--listen-tcp :9999` option
- **THEN** the CLI rejects the option at parse time; no such option exists in the spec and none SHALL be added without a separate network-auth proposal

#### Scenario: Unix abstract namespace rejected

- **WHEN** an operator attempts to bind on `@safari-browser-default` (Linux abstract namespace) via `--socket-path`
- **THEN** the daemon rejects the path; only filesystem-backed paths are permitted, because abstract sockets bypass the filesystem permission model that this spec relies on
