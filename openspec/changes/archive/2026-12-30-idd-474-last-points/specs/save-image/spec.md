## MODIFIED Requirements

### Requirement: --with-cookies uses JS fetch with 10 MB hard cap

When the user supplies `--with-cookies`, the subcommand SHALL fetch the resource through Safari's own `fetch()` API via `doJavaScript`, so that the request inherits the document's cookies, credentials, and session. The subcommand SHALL NOT use URLSession on this path.

The subcommand SHALL cap the resource size at 10 MB. It SHALL emit a stderr warning when the resource exceeds 5 MB but is still under the cap. When the resource exceeds 10 MB, the subcommand SHALL throw `downloadSizeCapExceeded(url:, capBytes:, actualBytes:)` and the `errorDescription` SHALL suggest dropping `--with-cookies` to use the default URLSession path if the resource does not require authentication.

The base64 payload transfer from Safari to Swift SHALL reuse the existing chunked read of `SafariBridge.doJavaScriptLarge` (`readResultSlot`) to avoid V8 O(n²) string-concatenation pathology (the same safety pattern established by #24 for `upload --js`).

The transfer SHALL be kept in a page slot of the call's own (`ResultSlot`, #190), never in fixed page globals: the fetch's progress, error, size and data URL SHALL be written to that slot only, and the slot SHALL be removed (best effort) when the call ends, whether it succeeded or failed (#341). After a step of the transfer that the page did not answer in time, that of a request to a daemon included, the page is busy and SHALL NOT be asked to remove it, which would be waited for again; the slot then stays until the page is left or a later command that keeps something in the page removes it. When the slot is gone before the fetch completes (the page was replaced), the subcommand SHALL fail with `downloadFailed` instead of waiting for the timeout. When Safari answers that a dialog stands in front of the page, before or during the transfer, the error SHALL be the one that names the dialog, and not `downloadFailed`.

#### Scenario: Two --with-cookies downloads on one page each get their own bytes

- **WHEN** two `save-image --with-cookies` calls run against the same page for two different resources
- **AND** the second call starts while the first is waiting for its fetch or reading its chunks
- **THEN** each call SHALL write the bytes of its own resource
- **AND** neither call SHALL clear or read the other call's transfer

#### Scenario: --with-cookies fetches through Safari and inherits session

- **WHEN** Safari is logged into `members.example.com` with an active session cookie
- **AND** the user runs `safari-browser save-image paid.jpg --url members.example.com --element "img.paid" --with-cookies`
- **THEN** the subcommand SHALL execute `fetch(src, {credentials: 'include'})` via doJavaScript
- **AND** SHALL NOT use URLSession for this download
- **AND** the response bytes SHALL be transferred as base64 via chunked read
- **AND** SHALL be written to `paid.jpg`

#### Scenario: --with-cookies beyond 10 MB fails closed

- **WHEN** the user runs `safari-browser save-image big.mp4 --element "video.demo" --track src --with-cookies`
- **AND** the video resource's FileReader data URL exceeds 10 MB
- **THEN** the subcommand SHALL throw `downloadSizeCapExceeded(url:, capBytes: 10485760, actualBytes:)`
- **AND** the `errorDescription` SHALL suggest dropping `--with-cookies` if the resource does not require authentication
- **AND** SHALL NOT write any file

#### Scenario: --with-cookies over 5 MB emits stderr warning

- **WHEN** a resource fetched via `--with-cookies` measures 7 MB
- **THEN** the subcommand SHALL emit a stderr warning indicating JS bridge overhead may be significant at this size
- **AND** SHALL proceed with the download
- **AND** SHALL write the file normally

#### Scenario: A --with-cookies transfer whose page does not answer in time

- **WHEN** a step of the transfer times out, reported by a daemon or by the command's own process
- **THEN** the command fails with `downloadFailed`, whose reason says that Safari did not answer in time, and sends the page nothing more

##### Example: a daemon and none

- **GIVEN** a transfer that was started in the page
- **WHEN** the next step times out, or fails for another reason
- **THEN** after the timeout no script follows, and after the other failure one that removes the transfer

### Requirement: Error cases cover missing src, unsupported tag, download failure

The subcommand SHALL define three additional fail-closed error paths specific to the resource-download pipeline (supplementing the #30 element errors it reuses):

- When the resolved element's tagName is supported (`img`, `source`, `picture`, `video`, `audio`, `svg`) but the chosen resource attribute (`currentSrc`, `src`, or `poster`) is empty, the subcommand SHALL throw `elementHasNoSrc(selector:, tagName:)`.
- When the resolved element's tagName is NOT in the supported list (e.g., `div`, `canvas`, `iframe`, `object`, `embed`), the subcommand SHALL throw `unsupportedElement(selector:, tagName:)`.
- When an HTTP request fails (non-2xx status code, network error, or timeout), the subcommand SHALL throw `downloadFailed(url:, statusCode:, reason:)` where `statusCode` is nil when no HTTP status arrived, as for a failed connection or a page that did not answer in time, and `reason` captures the specific failure. Without a status the message SHALL be the address and the reason, and SHALL NOT call it a network error or advise what only fits a status.
- When the address has no scheme, the subcommand SHALL throw `unsupportedURLScheme(url:, scheme:)` with an empty scheme, and the message SHALL say that the address has none. A scheme is a letter and then letters, digits, `+`, `-` and `.`, up to the first colon; text before a colon that is anything else, such as the start of a query, SHALL NOT be printed as one.

The address of a resource is chosen by the page and can carry a credential, so every error of the subcommand that names one (`downloadFailed`, `downloadSizeCapExceeded`, `unsupportedURLScheme`) SHALL carry it only in the shortened form that `document-targeting` defines for the addresses of tabs: without query, fragment, credentials and path parameters, and a `data:` address without its content. This holds for the message and for the value of the error, which a log prints. Any error of the network layer, whatever its type, and a script of `--with-cookies` that runs out of time, with and without the daemon, SHALL be turned into `downloadFailed`, because their own text can hold the whole address; a download that was cancelled is not a failure and stays a cancellation. When the text of an error that the page raised holds the address, it SHALL be shortened there too. When something was left out of the address, the message SHALL say that `--show-url` prints it whole; for a `data:` address it SHALL NOT.

With `--show-url`, a failed download (not a file that cannot be written after it) SHALL also print the whole address on stderr, with control characters escaped, and a `data:` address SHALL NOT be printed; the help of the flag SHALL say that. A download that was cancelled prints no address. The error itself stays the same.

Each of these errors SHALL NOT leave a partial file at the output path.

#### Scenario: img element with empty src fails closed

- **WHEN** a page contains `<img id="empty" src="">`
- **AND** the user runs `safari-browser save-image out.jpg --element "#empty"`
- **THEN** the subcommand SHALL throw `elementHasNoSrc(selector: "#empty", tagName: "img")`
- **AND** SHALL NOT write any file

#### Scenario: div element is unsupported

- **WHEN** a page contains `<div id="card">Not an image</div>`
- **AND** the user runs `safari-browser save-image out.jpg --element "#card"`
- **THEN** the subcommand SHALL throw `unsupportedElement(selector: "#card", tagName: "div")`
- **AND** the errorDescription SHALL list the supported tags
- **AND** SHALL NOT write any file

#### Scenario: HTTP 404 fails closed

- **WHEN** an img's src resolves to a URL returning HTTP 404
- **AND** the user runs `safari-browser save-image out.jpg --element "img.broken"`
- **THEN** the subcommand SHALL throw `downloadFailed(url:, statusCode: 404, reason:)`
- **AND** SHALL NOT write any file

#### Scenario: the address of a resource in an error

- **WHEN** a download fails and the address of the resource has a query, a fragment or credentials
- **THEN** no text of the error holds them

##### Example: a signed address that has expired

- **GIVEN** an image at `https://cdn.example/expired.jpg?X-Amz-Signature=MARKER` that the server answers with 403
- **WHEN** `safari-browser save-image out.jpg --element img` runs
- **THEN** the message has `https://cdn.example/expired.jpg?…`, `HTTP 403` and `--show-url`, and `MARKER` is in no text of the error

##### Example: a server that does not answer

- **GIVEN** an image with a query in its address, and a connection that fails
- **WHEN** the default download runs
- **THEN** the error is `downloadFailed` without a status, its reason has the code of the network error, and no text holds the query

##### Example: Safari does not answer in time

- **GIVEN** an image with `?sig=MARKER` in its address, and a script with that address that runs out of time after 30 seconds
- **WHEN** the download runs with `--with-cookies`
- **THEN** the error is `downloadFailed`, it says that Safari did not answer within 30 seconds, and no text holds `MARKER`

##### Example: the page repeats the address in its error

- **GIVEN** a page whose `fetch` throws `cannot load` and the address with `?sig=MARKER`
- **WHEN** the download runs with `--with-cookies`
- **THEN** the reason has the shortened address and not `MARKER`

#### Scenario: the whole address on request

- **WHEN** a download fails and `--show-url` was given
- **THEN** stderr has one line with the whole address, and the error is the same as without the flag

##### Example: --show-url

- **GIVEN** an address with a query and an escape character, and a `data:` address
- **WHEN** the line for each is made
- **THEN** the first has the whole address with the escape character escaped, and there is none for the second
