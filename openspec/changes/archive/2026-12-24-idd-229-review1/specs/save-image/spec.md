## MODIFIED Requirements

### Requirement: Error cases cover missing src, unsupported tag, download failure

The subcommand SHALL define three additional fail-closed error paths specific to the resource-download pipeline (supplementing the #30 element errors it reuses):

- When the resolved element's tagName is supported (`img`, `source`, `picture`, `video`, `audio`, `svg`) but the chosen resource attribute (`currentSrc`, `src`, or `poster`) is empty, the subcommand SHALL throw `elementHasNoSrc(selector:, tagName:)`.
- When the resolved element's tagName is NOT in the supported list (e.g., `div`, `canvas`, `iframe`, `object`, `embed`), the subcommand SHALL throw `unsupportedElement(selector:, tagName:)`.
- When an HTTP request fails (non-2xx status code, network error, or timeout), the subcommand SHALL throw `downloadFailed(url:, statusCode:, reason:)` where `statusCode` is nil for network errors and `reason` captures the specific failure.

The address of a resource is chosen by the page and can carry a credential, so every error of the subcommand that names one (`downloadFailed`, `downloadSizeCapExceeded`, `unsupportedURLScheme`) SHALL carry it only in the shortened form that `document-targeting` defines for the addresses of tabs: without query, fragment, credentials and path parameters, and a `data:` address without its content. This holds for the message and for the value of the error, which a log prints. Any error of the network layer, whatever its type, and a script of `--with-cookies` that runs out of time SHALL be turned into `downloadFailed`, because their own text can hold the whole address; a download that was cancelled is not a failure and stays a cancellation. When the text of an error that the page raised holds the address, it SHALL be shortened there too. When something was left out of the address, the message SHALL say that `--show-url` prints it whole; for a `data:` address it SHALL NOT.

With `--show-url`, a failed download (not a file that cannot be written after it) SHALL also print the whole address on stderr, with control characters escaped, and a `data:` address SHALL NOT be printed. The error itself stays the same.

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
