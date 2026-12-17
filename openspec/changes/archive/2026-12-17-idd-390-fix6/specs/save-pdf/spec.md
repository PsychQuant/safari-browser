## MODIFIED Requirements

### Requirement: save-pdf saves the displayed PDF without a request of its own

The `safari-browser` CLI SHALL provide a `save-pdf <path>` subcommand that writes the PDF document displayed by the targeted tab to `<path>`. It SHALL obtain the bytes only through one in-page `fetch` of the document's own URL with `cache: 'only-if-cached'` and `mode: 'same-origin'`. The page script SHALL contain no other network API, and the command itself SHALL open no network connection. When that fetch fails, the command SHALL fail and SHALL NOT retry with any other cache mode, request, or dialog. An answer with a status other than 200 SHALL fail the command with nothing saved. The command saves what that fetch answers. Without the flag, and with it while WebKit holds the document, that is what the tab holds: a server that sent part of a document gives that part, and the page check refuses most such files but not all (a PDF with incremental updates cut at an earlier revision is a complete PDF with fewer pages). It does not look at the server's status, which that answer does not show on WebKit: a PDF document answers 200 whatever the server sent, and a tab that arrived through a redirect is not refused. When a service worker controls the tab, the page script SHALL NOT call `fetch` unless `--allow-service-worker` is given, as the requirement "Only a PDF document is read, and a service worker's part is checked" states. With the flag, when WebKit does not hold the document of a tab a service worker controls, the fetch is handed to the service worker like any fetch of the page, and the service worker can answer it from the network: when a file is written, it is that answer, which can differ from what the tab displayed, and the verdict is then usually `seen` (`unconfirmed` when the read's timing entry is missing); when that answer is not 200 or not a PDF, nothing is written. The four errors that say no request was sent (WebKit does not hold the document, the answer is not 200, the body cannot be read, the bytes do not start with `%PDF-`) SHALL, for a read made with the flag on a tab a service worker controls, name the read's verdict and say what the timing entries for the address show, not more (`seen`: they show the service worker handled a fetch of it, and, for a read that got an answer, that the answer can be the service worker's; a read WebKit refused got no answer, so its message SHALL NOT speak of one; `not-seen`: they show no such fetch; `unconfirmed`: no entry shows either); when the command cannot read back from the page whether a service worker controls the tab, they SHALL say that the read may have gone to the service worker. For a read made with the flag on a tab no service worker controls they SHALL NOT name a service worker. The page script SHALL record on the slot whether a service worker controls the tab as soon as it has checked, and, for a read made with the flag on a controlled tab that fails, SHALL work out the read's verdict from the timing entries there are when it fails (a failure after the body was read keeps the verdict worked out then), so the command can read both back; the error for a document over the size limit, and the one for a copy that starts with `%PDF-` but is not a readable PDF, SHALL name the verdict the same way (the latter keeps the message pdf-cache gives it word for word and adds the verdict after it); a tab no service worker controls still never calls `performance`. For bytes that are not a PDF the verdict is that of the read that returned them. These messages SHALL keep the openings they had before #390, because a caller sorts the errors by their opening; only the error for bytes that are not a PDF SHALL open with "What the read returned" instead of "What the tab holds", and only when the verdict is `seen` or `unconfirmed`, or when the record of control cannot be read back. The command SHALL read the record back only for the errors that report it. For a read made without the flag they SHALL say that no request was sent and SHALL NOT name the exception, because without the flag a tab a service worker controls is refused before the fetch.

#### Scenario: a no-store PDF is saved with no new request

- **WHEN** a tab displays a PDF served with `Cache-Control: no-store`
- **AND** no service worker controls the tab, or one does, `--allow-service-worker` is given and WebKit holds the document
- **AND** the user runs `safari-browser save-pdf out.pdf --url "example.org/paper.pdf"`, with `--allow-service-worker` when a service worker controls the tab
- **THEN** `out.pdf` holds the same bytes the server sent
- **AND** the server receives no request for the document during the read

##### Example: a no-store PDF in a tab no service worker controls

- **GIVEN** a tab displays a PDF served with `Cache-Control: no-store` and no service worker controls the tab
- **WHEN** `save-pdf` reads it
- **THEN** the file is byte-identical to what the server sent, the server log gains no request for the document during the read, and the read reports the verdict `none`

#### Scenario: bytes WebKit does not hold are not fetched

- **WHEN** the in-page fetch rejects on a tab no service worker controls
- **THEN** the command exits 1 with an error saying WebKit does not hold the whole document or the page's policy blocked the read, and that no request for the document was sent
- **AND** the server receives no request

#### Scenario: bytes WebKit does not hold, on a tab a service worker controls

- **WHEN** a service worker controls the tab, WebKit does not hold the document at the tab's address, and `--allow-service-worker` is given
- **THEN** the read is handed to the service worker, which can answer it from the network, and a file is written only when that answer is a PDF, with the output reporting the verdict
- **AND** without the flag the tab is not read and the service worker receives nothing

##### Example: a controlled PDF tab whose address was never loaded

- **GIVEN** a local server that logs requests, and a service worker that answers every fetch from the network and reports each fetch event to that server, controlling a PDF tab whose address was changed with `history.replaceState` to a URL in its scope that was never loaded (the server answers 404 for it)
- **WHEN** `save-pdf` reads the tab without `--allow-service-worker`, and again with it
- **THEN** the first run fails with the service-worker error and, during it, the server log gains neither the service worker's report nor a request for that URL
- **AND** during the second run the server log gains the service worker's report and a request for that URL, and the run fails with the HTTP 404 error, whose message says a service worker that controls the tab can answer from the network, and writes no file

##### Example: a controlled PDF tab whose document is not held and the service worker answers it

- **GIVEN** the same service worker, controlling a PDF tab whose address was changed with `history.replaceState` to `doc.pdf?v=2`, which WebKit never loaded and which the server answers with the PDF
- **WHEN** `save-pdf` reads the tab without `--allow-service-worker`, and again with it
- **THEN** the first run fails with the service-worker error, writes no file, and the server log gains no request for that URL during it
- **AND** during the second run the server log gains a request for that URL, and the run saves the PDF the server sent and reports the verdict `seen`

#### Scenario: an answer that is not 200

- **WHEN** the fetch answers with a status other than 200
- **THEN** the command exits 1 and no file is written

#### Scenario: a tab that arrived through a redirect

- **WHEN** a tab displays a PDF it reached through a redirect
- **THEN** the file holds the PDF the tab displays

#### Scenario: an error names the service worker only for a read made with the flag

- **WHEN** `save-pdf` fails after the fetch (WebKit does not hold the document, the answer is not 200, the body cannot be read, or the bytes do not start with `%PDF-`)
- **THEN** without `--allow-service-worker` the message says that no request was sent and does not mention a service worker, and with the flag on a tab a service worker controls it names the read's verdict and what the timing entries for the address show, on a tab no service worker controls it does not mention a service worker, and when the page's record of control cannot be read back it says that the read may have gone to the service worker

##### Example: the exception in the error messages

| Flag and tab | Failure | Message |
| --- | --- | --- |
| not given | WebKit does not hold the document | no request was sent; no service worker named |
| given, controlled, no timing entry for the read | WebKit does not hold the document | `unconfirmed`: no timing entry for the address shows whether the service worker handled the read |
| given, controlled, an entry with `workerStart` above 0 | WebKit does not hold the document | `seen`: the timing entries for the address show the service worker handled a fetch of it; no answer is spoken of |
| given, uncontrolled | WebKit does not hold the document | no request was sent; no service worker named |
| given, the page's record of control cannot be read back | WebKit does not hold the document | the read may have gone to a service worker |
| not given | the answer is 404 | no request was sent; no service worker named |
| given, controlled, an entry with `workerStart` above 0 | the answer is 404 | opens "The tab answered with HTTP 404"; `seen` |
| given, controlled, an entry with `workerStart` above 0 | the document is over the size limit | `seen` |
| given, verdict `seen` | the bytes do not start with `%PDF-` | opens "What the read returned"; `seen` |
| given, controlled, an entry with `workerStart` above 0 | the copy starts with `%PDF-` but is not a readable PDF | opens "The copy starts with %PDF- but is not a readable PDF"; `seen` |
| given, verdict `not-seen` | the bytes do not start with `%PDF-` | opens "What the tab holds"; `not-seen`: the timing entries for the address show no fetch the service worker handled |
| not given | the bytes do not start with `%PDF-` | opens "What the tab holds"; no request was sent; no service worker named |
| given, uncontrolled | the bytes do not start with `%PDF-` | opens "What the tab holds"; no service worker named |

---
