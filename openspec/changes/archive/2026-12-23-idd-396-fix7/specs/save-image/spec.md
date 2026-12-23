## MODIFIED Requirements

### Requirement: --with-cookies uses JS fetch with 10 MB hard cap

When the user supplies `--with-cookies`, the subcommand SHALL fetch the resource through Safari's own `fetch()` API via `doJavaScript`, so that the request inherits the document's cookies, credentials, and session. The subcommand SHALL NOT use URLSession on this path.

The subcommand SHALL cap the resource size at 10 MB. It SHALL emit a stderr warning when the resource exceeds 5 MB but is still under the cap. When the resource exceeds 10 MB, the subcommand SHALL throw `downloadSizeCapExceeded(url:, capBytes:, actualBytes:)` and the `errorDescription` SHALL suggest dropping `--with-cookies` to use the default URLSession path if the resource does not require authentication.

The base64 payload transfer from Safari to Swift SHALL reuse the existing chunked read of `SafariBridge.doJavaScriptLarge` (`readResultSlot`) to avoid V8 O(n²) string-concatenation pathology (the same safety pattern established by #24 for `upload --js`).

The transfer SHALL be kept in a page slot of the call's own (`ResultSlot`, #190), never in fixed page globals: the fetch's progress, error, size and data URL SHALL be written to that slot only, and the slot SHALL be removed (best effort) when the call ends, whether it succeeded or failed (#341). After a step of the transfer that the page did not answer in time, that of a request to a daemon included, the page is busy and SHALL NOT be asked to remove it, which would be waited for again; the slot then stays until the page is left or a later command that keeps something in the page removes it. When the slot is gone before the fetch completes (the page was replaced), the subcommand SHALL fail with `downloadFailed` instead of waiting for the timeout.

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
- **THEN** the command fails with that timeout and sends the page nothing more

##### Example: a daemon and none

- **GIVEN** a transfer that was started in the page
- **WHEN** the next step times out, or fails for another reason
- **THEN** after the timeout no script follows, and after the other failure one that removes the transfer
