## MODIFIED Requirements

### Requirement: Output shows the URL without its secrets

On success the command SHALL print one line with the destination path, size, page count, and the tab's URL, followed by `  service worker: <verdict>` when the verdict is not `none`, or with `--json` one object with `path`, `size`, `pages`, `source` (`"tab"`), `url`, and `service_worker` (the verdict). The scripts this command writes SHALL NOT contain the address, because a script is a process argument, which the list of processes shows, and a daemon log entry, and the page SHALL report back only the protocol, host and path. That SHALL pass through `URLText.redactURL`, so a path parameter does not appear either. Finding the tab is outside this: a target flag's guard contains what the caller typed, and `--url` reads the tabs' URLs as every command does. A failure inside the page SHALL report the error's name and not its message, whose text is WebKit's and can carry the URL.

#### Scenario: a signed URL

- **WHEN** the tab's URL is `https://cdn.example.org/main.pdf?X-Amz-Signature=SECRET` and the target flag does not name the query
- **THEN** neither the output, nor any error message, nor any script sent to Safari contains `SECRET`

#### Scenario: a rejection whose message carries the URL

- **WHEN** the fetch rejects with `new TypeError('Load failed for https://x/?SECRET')`
- **THEN** the error reports `TypeError` and does not contain `SECRET`

#### Scenario: the verdict in the output

- **WHEN** a save succeeds
- **THEN** the text line ends with the service-worker verdict only when it is not `none`, and the JSON object always has `service_worker`

##### Example: the verdict in the text and JSON output

| Verdict | Text line ends with | JSON `service_worker` |
| --- | --- | --- |
| `none` | `from tab https://x/doc.pdf` | `"none"` |
| `not-seen` | `from tab https://x/doc.pdf  service worker: not-seen` | `"not-seen"` |
| `seen` | `from tab https://x/doc.pdf  service worker: seen` | `"seen"` |
| `unconfirmed` | `from tab https://x/doc.pdf  service worker: unconfirmed` | `"unconfirmed"` |
