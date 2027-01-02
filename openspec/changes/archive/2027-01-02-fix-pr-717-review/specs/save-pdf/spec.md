## MODIFIED Requirements

### Requirement: The transfer belongs to one call and one document

The page script SHALL park the result in a slot made for this call by `ResultSlot.make()`, and the command SHALL read it through the checked chunks of the js-execution requirement "Checked chunk transfer" (`SafariBridge.readBase64`, over `visitResultSlot`). Each chunk SHALL be decoded as it arrives, so that the whole base64 text is never held in the command. The size and length the page reports SHALL be checked before they are used: the size SHALL NOT exceed `TabPDFReader.maxBytes`, and the length SHALL be the base64 length of that size. The decoded byte count SHALL equal the size the page reported, or the command SHALL fail. When the slot is gone (the page was replaced), the command SHALL fail with a page-replaced error. When the page reports a size above `TabPDFReader.maxBytes` (268,435,456 bytes), the command SHALL fail before encoding the bytes. When the page does not report a result within `TabPDFReader.deadlineSeconds` (60 seconds, counted from before the read is started), the command SHALL fail; a result arriving after that is not taken. The transfer back is not under this deadline. When the page script does not run, because the document is still loading or its policy forbids scripts, the command SHALL say that and not report a damaged reply. The command SHALL remove its slot when it finishes, unless the tab has stopped answering. The status script SHALL answer one of `gone`, `wait`, `ok:<bytes>:<len>:<verdict>` with `<verdict>` one of `none`, `not-seen`, `seen` and `unconfirmed`, or `fail:<code>:<detail>` with a known code and a detail of the form that code takes (empty for `service-worker`, a number for `status` and `too-large`, any text for `not-pdf`, `not-held` and `read-failed`); any other answer, including `ok:<bytes>:<len>` without a verdict, SHALL be a damaged reply. An `ok` answer SHALL come together with the address the page script read, already without its query, fragment and credentials, as `PDF1:` and a JSON array of the two texts, so that the address is not asked for separately; when the page has no such address, or one of more than 16384 UTF-16 units, the `ok` answer comes alone and the address is asked for. An address that has a query, a fragment, credentials, a control character or a backslash, or no scheme, and a `PDF1:` answer of any other form, SHALL be a damaged reply.

#### Scenario: the page is replaced during the read

- **WHEN** the slot disappears after the page reported success and before the last chunk is read
- **THEN** the command exits 1, no file is written at the destination, and no temporary file remains

#### Scenario: two calls on one page

- **WHEN** two `save-pdf` calls run on the same tab at the same time
- **THEN** each reads its own slot and each file holds the complete document

#### Scenario: a tab that runs no scripts

- **WHEN** the start script does not answer `started`
- **THEN** the command exits 1 saying the tab is not running scripts, and no file is written

#### Scenario: a reply outside the closed format

- **WHEN** the status script answers anything other than `gone`, `wait`, `ok:<bytes>:<len>:<verdict>` with one of the four verdicts, or `fail:<code>:<detail>` with a known code and a detail of the form that code takes (empty for `service-worker`, a number for `status` and `too-large`, any text for `not-pdf`, `not-held` and `read-failed`)
- **THEN** the command exits 1 reporting a damaged reply

##### Example: the closed status format

| Status answer | Read as |
| --- | --- |
| `ok:3:4:none` | success, 3 bytes in 4 characters, verdict `none` |
| `ok:3:4:not-seen` | success, verdict `not-seen` |
| `ok:3:4:unconfirmed` | success, verdict `unconfirmed` |
| `ok:3:4` | damaged reply |
| `ok:3:4:maybe` | damaged reply |
| `fail:service-worker:` | the service-worker error |
| `fail:service-worker:x` | damaged reply |
| `fail:status:abc` | damaged reply |
| `fail:sw-seen:` | damaged reply |
| `fail:sw-unconfirmed:` | damaged reply |
| `fail:not-held:AbortError` | WebKit does not hold the document, detail `AbortError` |
| `fail:read-failed:` | the body could not be read, empty detail |

#### Scenario: the address comes with the answer that the read is done

- **WHEN** the page reports success together with an address
- **THEN** the address is printed without another script that asks for it, and an address that is not in the shortened form is a damaged reply

##### Example: addresses in the answer

| Address | Read as |
| --- | --- |
| `https://cdn.example.org/1-s2.0/main.pdf` | the address |
| `https://a.example/x?a=1` | damaged reply |
| `https://a.example/x#tail` | damaged reply |
| `https://user@a.example/x` | damaged reply |
| `invalid` | damaged reply |
