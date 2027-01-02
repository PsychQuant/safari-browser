## ADDED Requirements

### Requirement: The tab of save-image is looked up once

When the target was already resolved to one tab, as with `--first-match` and a URL pattern or with `--profile` and a pattern, `save-image` SHALL NOT list the windows again to check the target before it reads the element. It SHALL still check that window for a dialog, and the read of the element SHALL still check that the tab is the one that was resolved. Every other target SHALL be checked before the element is read, as before.

#### Scenario: The tab is known before the element is read

- **WHEN** the target was resolved to one tab, and the element is then read from it
- **THEN** the windows are listed once, and once more only when the tab is no longer where it was

##### Example: --first-match

- **GIVEN** `save-image --element img --url w1.example --first-match`, and a matching tab that goes to another address after the first listing
- **WHEN** the command reads the element
- **THEN** the windows are listed twice in all, the second time because the tab left the pattern

## MODIFIED Requirements

### Requirement: --with-cookies uses JS fetch with 10 MB hard cap

When the user supplies `--with-cookies`, the subcommand SHALL fetch the resource through Safari's own `fetch()` API via `doJavaScript`, so that the request inherits the document's cookies, credentials, and session. The subcommand SHALL NOT use URLSession on this path.

The subcommand SHALL cap the resource size at 10 MB. It SHALL emit a stderr warning when the resource exceeds 5 MB but is still under the cap. When the resource exceeds 10 MB, the subcommand SHALL throw `downloadSizeCapExceeded(url:, capBytes:, actualBytes:)` and the `errorDescription` SHALL suggest dropping `--with-cookies` to use the default URLSession path if the resource does not require authentication.

The fetch SHALL have 30 seconds to complete. The time SHALL be counted on a clock that does not go back, from before the script that starts the fetch is sent, and SHALL include the time of each call to Safari and of each wait between two of them. While the fetch is not done the subcommand SHALL wait 100 milliseconds, or until the limit when that is sooner, before it asks the page again; it SHALL NOT start to ask at or after the limit, also when the start alone took that long. A question that was sent before the limit is not cut short by it, and its reply SHALL be used when it says that the fetch is done, also when it arrives after the limit. Otherwise the subcommand SHALL fail with `downloadFailed`, whose reason is `fetch did not complete within 30 seconds`; a limit that is not a whole number of seconds is named with its decimals. Reading the bytes back afterwards is not under this limit.

The reply that says that the fetch is done SHALL carry the size of the resource, the length of the data URL and the error of the fetch, if any, so that none of them is asked for separately. The size and the length SHALL be checked before they are used: the size against the cap, and the length against what a data URL of that size can have.

The base64 payload transfer from Safari to Swift SHALL go through the checked chunks of the js-execution requirement "Checked chunk transfer" (`SafariBridge.readBase64`, over `visitResultSlot`), and each chunk SHALL be decoded as it arrives, so that the whole base64 text is never held in the command. When the text is not the base64 of exactly the announced number of bytes, the subcommand SHALL fail with `downloadFailed` and write no file. The chunks avoid V8 O(n²) string-concatenation pathology (the same safety pattern established by #24 for `upload --js`).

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

#### Scenario: A --with-cookies fetch and its time limit

- **WHEN** the fetch in the page takes about as long as the limit, or longer
- **THEN** no question to the page starts at or after the limit, and a reply to an earlier one is used when it says that the fetch is done

##### Example: the page says it is done just after the limit

- **GIVEN** a limit of 30 seconds, a page that says at 29.85 seconds that it is not done, and a next question that is sent at 29.95 seconds and takes 0.1 seconds
- **WHEN** the reply arrives at 30.05 seconds and says that the fetch is done
- **THEN** the download goes on with that reply

##### Example: the page is still waiting at the limit

- **GIVEN** a page that answers after the limit that the fetch is not done
- **WHEN** the limit is 30 seconds, and when it is 2.5 seconds
- **THEN** the page is not asked again, and the reason is `fetch did not complete within 30 seconds`, and `fetch did not complete within 2.5 seconds`

#### Scenario: The scripts of a --with-cookies download

- **WHEN** a download succeeds whose fetch is done at the first question and whose data URL takes two chunks
- **THEN** five scripts are sent: the start, the question, the two chunks and the removal of the transfer
