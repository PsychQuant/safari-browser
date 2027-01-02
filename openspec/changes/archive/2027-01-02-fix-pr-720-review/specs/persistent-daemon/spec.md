## MODIFIED Requirements

### Requirement: Daemon subcommand group for lifecycle management

The CLI SHALL expose a `daemon` subcommand group with exactly four operations: `start`, `stop`, `status`, `logs`. `start` SHALL fork a detached daemon process, wait until the socket is accepting connections, and exit with status 0; if a live daemon already exists for the resolved `<NAME>`, `start` SHALL be a no-op that exits 0. `stop` SHALL send a shutdown request to the socket and wait for the daemon process to exit; if no daemon is running, `stop` SHALL be a no-op that exits 0. `status` SHALL print the daemon's pid, uptime, total served request count, count of pre-compiled scripts, and wall-clock timestamp of the last request, with its offset from UTC. A request for the status SHALL NOT count as the last request, which it would always be; when there was no other, `status` SHALL say `none`, and when the daemon does not send the time, because it is of an older version, SHALL say that it is not known. `logs` SHALL print the daemon's log file, and say that there is none when there is none.

`logs --tail N` SHALL print only the last N lines, and read the file from its end, in blocks, no further back than it needs. N is a whole number from 0 to 9223372036854775807; 0 prints nothing, and a number above the lines of the file prints them all. Another value is a usage error, and nothing is read. A line is the bytes up to and with a line feed; the bytes behind the last line feed are a line as well, without one, and an empty line counts. What is printed SHALL be these bytes unchanged. The end of the file is the one it had when it was opened: what the daemon writes after that is not printed, and a file that was put in its place is not read.

When the lines to print hold bytes that are not valid UTF-8, `--tail` SHALL fail and print none of them; such bytes in the lines before SHALL NOT matter. Like `logs` alone, and like the daemon that writes there, `--tail` SHALL follow a symbolic link at the place of the log. What is not a regular file, a link to it included, SHALL be refused.

#### Scenario: Start is idempotent

- **WHEN** the user runs `safari-browser daemon start` twice in a row
- **THEN** both invocations exit with status 0, and exactly one daemon process is running

#### Scenario: Stop is idempotent

- **WHEN** the user runs `safari-browser daemon stop` and no daemon is running
- **THEN** the invocation exits with status 0 without printing an error

#### Scenario: Status includes required fields

- **WHEN** the user runs `safari-browser daemon status` against a running daemon
- **THEN** the output includes, at minimum: pid, uptime, served request count, pre-compiled script count, and last request timestamp
- **AND** the count is the number of handles in the cache; reading it does not wait for a script that is running

##### Example: the number of compiled scripts

- **GIVEN** a daemon that has just started
- **WHEN** it has run `return 1`
- **THEN** its status says 1 pre-compiled script, and 2 after `return 2`

##### Example: the last request

- **GIVEN** a daemon that was only asked for its status
- **WHEN** it runs a script at time T, and is asked for its status twice after that
- **THEN** it has no last request before the script, and T is its last request in both answers

##### Example: what the command prints

- **GIVEN** a daemon named `work` that has just started
- **WHEN** `daemon status --name work` runs, then a script, then `daemon status --name work` again
- **THEN** the line `last request:` says `none` the first time, and the time of the script the second time

#### Scenario: The last lines of the log

- **WHEN** the user runs `safari-browser daemon logs --tail N`
- **THEN** the last N lines of the log are printed as they are in the file

##### Example: which lines

| Log | N | Printed |
| --- | - | ------- |
| `first\n\nlast\n` | 0 | nothing |
| `first\n\nlast\n` | 1 | `last\n` |
| `first\n\nlast\n` | 2 | `\nlast\n` |
| `first\n\nlast` | 1 | `last` |
| `first\n\nlast` | 9223372036854775807 | `first\n\nlast` |
| empty | 1 | nothing |

##### Example: values that are refused

- **WHEN** N is `-1`, `9223372036854775808`, `1.5` or `x`
- **THEN** the command line is refused

##### Example: the log grows and is replaced

- **GIVEN** a log `one\n` that a daemon has open
- **WHEN** it writes `second\n`, and then the file is renamed, a new one with `new` is put in its place, and the daemon writes `old writer\n`
- **THEN** `--tail 1` prints `second\n` after the first write, and `new` at the end

##### Example: a link at the place of the log

- **GIVEN** a symbolic link at the place of the log, through which the daemon wrote `one\n` and `two\n`
- **WHEN** `--tail 1` reads it
- **THEN** it prints `two\n`

##### Example: not a regular file

- **WHEN** a folder, a named pipe or `/dev/null` is at the place of the log, or a link to one
- **THEN** `--tail 1` fails at once

##### Example: bytes that are not valid UTF-8

- **GIVEN** a log of the line FF and the line `two`
- **WHEN** `--tail 1` and `--tail 2` read it
- **THEN** the first prints `two\n`, and the second fails

### Requirement: Daemon log redaction

The daemon SHALL redact or truncate sensitive payloads in its log file at `${TMPDIR:-${_refuse_per_permissions_requirement}}/safari-browser-<NAME>.log`. Specifically:

1. For `applescript.execute` / `Safari.js` / any method whose params include arbitrary user-provided code or text, the `params.code` / `params.source` field SHALL be replaced with the literal string `<redacted N bytes>` in the log (where N is the original byte length). The raw code SHALL NEVER be written to the log. For `exec.runScript`, the request is logged whether or not the handler accepts it, so the replacement SHALL apply to every value of a step under a key other than `cmd`, `var` and `onError`, whatever its type (a string by its byte count, a number, a boolean or null by the bare marker, an array or object element by element), and to a `steps` value, or a step, that is not the expected shape, whole: a step carries what a person typed (`fill`, `type`, `storage ... set`), a stored value, the code of a `js` step, or the literals of an `if` expression, and a typo'd key or an `args` that is not an array must not turn a password into a logged value. The step's command name, its `var` name and its `onError` value, and the envelope's `targetArgs`, SHALL be kept, since they show which step failed (a `--url` inside a step's own `args` is redacted with the rest).
2. For methods whose `result` returns DOM content, cookies, storage values, page source, or text extraction, the result SHALL be truncated to at most 256 bytes in the log with a trailing `…(truncated)` marker. Metadata about the result (byte count, content type) MAY be logged in full. For `exec.runScript`, whose result carries what each step returned and error messages that can quote a selector or typed text, each step's `value` and `error.message` SHALL be replaced by their size (`<redacted N bytes>`) instead; the step number, status, variable name, skip reason and error code SHALL be kept, and a result that is not that shape SHALL be replaced whole. A result of any method that is not valid JSON SHALL be replaced by its size.
   An address in a result, and in what is left of the params (the target of `exec.runScript`, for example), SHALL lose its query, fragment, credentials and path parameters, each replaced by `…` (#230), and for a result that SHALL happen before it is cut, because credentials that are cut in two are not known for what they are. An address is a scheme followed by a colon and two slashes, up to the next white space, control character (below U+0020, or U+007F), double quote or angle bracket, or to a `data:` or `javascript:` before that. A backslash counts as a slash, because JSON can write `https:\/\/`; so `x:\\srv\share?a` is shortened as well, and in `file:///a@b.pdf` the text before the `@` reads as credentials (see document-targeting). `data:` or `javascript:` with something behind it is an address up to the end of the line, because what follows can hold white space, quotes and angle brackets; when a double quote stands right before it, it ends at the next double quote that no backslash stands before. It can stand right behind other text, such as a comma, a bracket or a line break as JSON writes it (`\n`), but not behind an ASCII letter, or behind a digit, `+`, `-` or `.` that follows one: `metadata:x` is text. `data:` with white space, a double quote or an angle bracket behind it (`data: none`) is text; a single quote does not make it one, because it can begin what the address holds. Of a long result only the start SHALL be searched, 65,536 characters (Unicode scalars) and what follows them up to the next character that ends an address, and what is behind that SHALL NOT be logged, also when the start is far below the limit once its addresses are shortened. A large result is read back in pieces, each a request of its own: a piece after the first can begin in the middle of an address and SHALL be replaced by its size (`<redacted N bytes>`). The visibility of the tabs in front, which `documents --json` asks for, is no such piece, whatever the ids of the windows are. The scheme, host and path SHALL NOT be shortened for their length; only the limit of 256 bytes applies to them. An address without a scheme (`/p?token=…`) or without the slashes (`about:blank#…`, `mailto:…`), and a secret that is part of a path, are not told from other text and stay. The `error` field of a line is not touched: it can have the address that the caller gave (`--url-exact …`) as it is, and an error of a script can quote a piece of the code in the `result`. A message inside a result (`errorKind` and `message` of `applescript.execute`) loses the same parts of an address as any other result, and nothing else is taken from it but by the limit. What the caller receives SHALL NOT change.
3. Metadata about every request SHALL be preserved in the log: method name, `requestId`, client-visible error codes, wall-clock timestamps, and duration. This metadata SHALL NOT be redacted because it is the primary debugging surface.
4. An operator-controlled environment variable `SAFARI_BROWSER_DAEMON_LOG_FULL=1` MAY disable redaction for local-debugging sessions. When disabled, the daemon SHALL emit a single startup warning line to stderr stating that sensitive content is being logged verbatim.

#### Scenario: js reading cookies does not leak into log

- **WHEN** the daemon serves `safari-browser js "document.cookie" --daemon` and the result is a 512-byte cookie string
- **THEN** the log contains the method, requestId, duration, result-byte-count, and the first 256 bytes of the result with `…(truncated)` appended; it SHALL NOT contain the full 512-byte cookie

#### Scenario: An address in the log has no query

- **WHEN** a request whose result or target holds an address is logged without `SAFARI_BROWSER_DAEMON_LOG_FULL=1`
- **THEN** the `params` and the `result` of its line have the scheme, the host and the path of the address, and nothing of its query, fragment or credentials

##### Example: what the result of a request keeps

| Result | In the log |
| ------ | ---------- |
| `https://h.example/p?sig=SECRET` | `https://h.example/p?…` |
| `https://h.example/p#token=SECRET` | `https://h.example/p#…` |
| `https://me:SECRET@h.example/p` | `https://…@h.example/p` |
| `data:text/html,SECRET` | `data:…` |
| `data:text/html,<p title='a'>SECRET</p>` | `data:…` |
| `data:text/html,<input value="SECRET"> SECRET` | `data:…` |
| `data:text/html,SECRET` and a second line `end` | `data:…` and the second line |
| `javascript:go('SECRET')` | `javascript:…` |
| `JavaScript:go("a","SECRET")` | `JavaScript:…` |
| `javascript: go('SECRET')` | `javascript:…` |
| `{data:'SECRET', id: 7}` | `{data:…` |
| `https://a.example/x,javascript:login('SECRET')` | `https://a.example/x,javascript:…` |
| `{"a":"x\ndata:text/plain,SECRET"}` | `{"a":"x\ndata:…` |
| `https://h.example/metadata:x and x-data:y` | the same |
| `<a href=https://h.example/p?x=SECRET>text</a>` | `<a href=https://h.example/p?…>text</a>` |
| `https://h.example/p?x=SECRET<br>text` | `https://h.example/p?…<br>text` |
| `{"next":"https:\/\/h.example\/p?sig=SECRET","n":1}` | `{"next":"https:\/\/h.example\/p?…","n":1}` |
| `x:\\srv\share?SECRET rest` | `x:\\srv\share?… rest` |
| `https://h.example/p?a=SECRET`, U+3000 or U+00A0, `hello` | `https://h.example/p?…`, that character and `hello` |
| `https://h.example/p?a=SECRET`, U+007F, `hello` | `https://h.example/p?…\x7Fhello` |
| `https://h.example/` with a folder name of 200 characters and `/report.pdf` | the same |
| `Can't open https://h.example/p?page=SECRET (-1728)` | `Can't open https://h.example/p?… (-1728)` |
| a list of windows with `"https://a.example/x?k=SECRET"` in it | the same list with `"https://a.example/x?…"` |
| `plain text, 3:4, data: none` | the same |

##### Example: the message of a failed request

- **GIVEN** a result with the `errorKind` `executeFailed` and the `message` `Can't open https://h.example/p?page=SECRET (-1728)`
- **WHEN** it is logged
- **THEN** the message is `Can't open https://h.example/p?… (-1728)`, and the kind stays

##### Example: an address at the limit

- **GIVEN** a result with an address whose credentials lie across its 256th byte, or across the place up to which a long result is searched for addresses
- **WHEN** it is logged
- **THEN** no part of the credentials is in the log

##### Example: a large result that is read back in pieces

- **GIVEN** a result above 262,144 UTF-16 units, whose second piece begins with `f.pdf?X-Amz-Signature=SECRET`
- **WHEN** the two pieces are logged
- **THEN** the first one is logged as any result is, and of the second one the log has the size
- **AND** the answer `300000:visible`, U+001D, `https://h.example/p?sig=SECRET` and U+001E, about the tab in front of window 300000, keeps its scheme, host and path

##### Example: the target of a request

- **GIVEN** an `exec.runScript` request with `--url-exact https://h.example/p?sig=SECRET`
- **WHEN** it is logged
- **THEN** the log names `--url-exact` and the host, and not `SECRET`

##### Example: a request through the socket

- **GIVEN** a daemon whose `applescript.execute` answers `https://h.example/p?sig=SECRET`
- **WHEN** a client asks it
- **THEN** the client gets the whole address, and the line in the log does not have `SECRET`

#### Scenario: AppleScript compile errors stay visible

- **WHEN** the daemon serves `applescript.execute` with a malformed source and the result is a compile error
- **THEN** the error code and message are logged, because error metadata aids debugging; of the message only the parts of an address that the list above names are taken away, and what is beyond the limit of 256 bytes

#### Scenario: LOG_FULL opt-out emits warning

- **WHEN** the daemon starts with `SAFARI_BROWSER_DAEMON_LOG_FULL=1`
- **THEN** stderr shows a single line warning that redaction is disabled; subsequent log entries contain un-truncated params and results

#### Scenario: A result that is not JSON

- **WHEN** the result of a request is not valid JSON
- **THEN** the log holds its size and nothing of its text

##### Example: a result that is not JSON

- **GIVEN** the result `s3cr3t {`, 8 bytes, of `applescript.execute`, of `exec.runScript` or of another method
- **WHEN** the request is logged
- **THEN** the line holds `<redacted 8 bytes` and does not hold `s3cr3t`

#### Scenario: a malformed exec step does not leak into the log

- **WHEN** the daemon is sent an `exec.runScript` request with a step `{"cmd":"fill","arg":["#pw","hunter2"]}` (a typo'd key) or `{"cmd":"fill","args":"hunter2"}` or a step that is a bare string, and rejects it
- **THEN** the log entry for the request SHALL NOT contain `hunter2` or `#pw`

#### Scenario: an exec script's results are redacted in the log

- **WHEN** an `exec.runScript` request returns a step with `value` `s3cr3t-token` and a failing step whose error message quotes the selector `#password`
- **THEN** the log SHALL contain the step numbers, the statuses and the error code, and SHALL NOT contain `s3cr3t-token` or `#password`

#### Scenario: an exec script's typed text does not leak into the log

- **WHEN** the daemon serves an `exec.runScript` request whose steps are `fill "#password" "hunter2"` and `storage local set token "s3cr3t"`
- **THEN** the log contains the method, the step command names and the target arguments, and `<redacted 7 bytes>` and `<redacted 6 bytes>` in place of the arguments; it SHALL NOT contain `hunter2` or `s3cr3t`
