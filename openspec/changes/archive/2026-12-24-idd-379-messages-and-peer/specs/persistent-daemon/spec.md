## MODIFIED Requirements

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

#### Scenario: TCP binding attempt rejected

- **WHEN** an operator tries to start the daemon with a hypothetical `--listen-tcp :9999` option
- **THEN** the CLI rejects the option at parse time; no such option exists in the spec and none SHALL be added without a separate network-auth proposal

#### Scenario: Unix abstract namespace rejected

- **WHEN** an operator attempts to bind on `@safari-browser-default` (Linux abstract namespace) via `--socket-path`
- **THEN** the daemon rejects the path; only filesystem-backed paths are permitted, because abstract sockets bypass the filesystem permission model that this spec relies on

### Requirement: Client requires a capability before sending a request that needs it

The client SHALL check, after the version check and before writing any request byte, that the daemon announced every capability the request needs: `"sourceForm"` for an `applescript.execute` request that carries `resultForm: "sourceForm"`, and for every `exec.runScript` request; `"valuesInCode"` for an `exec.runScript` request with a `$name` or `${raw:name}` in the code of a step. The check SHALL come before the request-size check of "Client rejects known oversize requests before transmission": against a daemon without the capability, an oversize `exec` script runs step by step instead of failing with `requestTooLarge`. Without the capability the client SHALL raise a pre-send error whose fallback line says that the running daemon predates the feature and to run `safari-browser daemon stop` and then `safari-browser daemon start` (nothing starts a daemon on its own), where `safari-browser` SHALL be written as the path of the program that is running, ready for a shell, because the one on the PATH can be another build (#379); the note of `exec` about a marker that is not applied SHALL name it the same way; the router SHALL print that line and run the request on the stateless path, and `exec` SHALL run the script step by step. Each step then runs as its own command, which checks the capability again for its own requests, so an `exec` script prints one line for the withheld `exec.runScript` and, when it is `"sourceForm"` that is missing, one more for each step that enumerates windows, plus one when `exec --window N --profile P` resolves the window in the parent before routing (`pinWindowAtStart`). This covers every daemon from before this change that passes the version check: unstamped builds (#320), and installed releases from before #304, which announce the same unstamped identity. The client SHALL NOT rerun a request after it was sent: an empty answer from a daemon that announced the capability SHALL be returned as it is.

#### Scenario: A daemon from before this change is not asked

- **WHEN** daemon mode is on and the daemon's handshake has no `capabilities` field
- **THEN** a source form request sends zero request bytes to it, and so does the `exec.runScript` request of an `exec` script
- **AND** each withheld request prints one `[daemon fallback: …]` line naming `safari-browser daemon stop` and `safari-browser daemon start`
- **AND** the source form request runs with `osascript -s s`, and the `exec` script runs step by step; each step is its own command, which sends its own requests and prints its own line when it enumerates windows

##### Example: the program that the line names

| Path of the running program | Written as |
| --------------------------- | ---------- |
| `bin/safari-browser` in the home folder | `~/bin/safari-browser` |
| `/opt/tools/safari-browser` | `/opt/tools/safari-browser` |
| a path with a space or a quote | the whole path in single quotes |

#### Scenario: an oversize exec script and a daemon without the capability

- **WHEN** the daemon announces a request-line limit smaller than an `exec` script's request but does not announce `"sourceForm"`
- **THEN** the client raises the missing-capability error first, prints its fallback line, and runs the script step by step, instead of failing with `requestTooLarge`

#### Scenario: A daemon that announced the capability answers with nothing

- **WHEN** a daemon whose handshake lists `"sourceForm"` answers the enumeration with an empty output
- **THEN** no fallback line is printed and the enumeration fails with `windowEnumerationCorrupt`

#### Scenario: A script that puts a value into code

- **WHEN** the daemon announces `"sourceForm"` but not `"valuesInCode"`, and a script has a `$name` in the code of a `js` step
- **THEN** the client sends no `exec.runScript` request and prints the fallback line

##### Example: a daemon from before values in code

- **GIVEN** a daemon that announces only `"sourceForm"`
- **WHEN** the client has a script with the code `return 'a' + $t`
- **THEN** no request is sent, one line names `safari-browser daemon stop` and `safari-browser daemon start`, and the script goes to the step-by-step path

## ADDED Requirements

### Requirement: An error of the daemon reads as it does without it

When a handler of the daemon fails with an error that has a text for people, the daemon SHALL send that text as the `message` of the error, so that the user reads what the command prints without the daemon, advice included (#379). Any other error SHALL be sent as the program describes it. The log SHALL keep the error as the program describes it.

#### Scenario: An error of a handler

- **WHEN** a request fails in the daemon because no tab matches its target
- **THEN** the message is the one of the command without the daemon

##### Example: what the client reads

- **GIVEN** a handler that fails with a document-not-found error for `plaud`, and one that fails with an error of the daemon itself
- **WHEN** the client asks both
- **THEN** the first message is the text that the error has for the user, and the second is `exec.runScript envelope: no steps`
