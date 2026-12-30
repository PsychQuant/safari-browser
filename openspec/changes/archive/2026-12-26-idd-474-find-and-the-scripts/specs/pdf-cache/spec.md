## MODIFIED Requirements

### Requirement: The listing is for a person who identifies a PDF

A row of `pdf-cache list` is not tied to any tab, and its URL has no query, so a row with the URL of a tab can be a different PDF. This closed list of places SHALL say that a row is not tied to any tab and that it is for a PDF a person identifies, and none SHALL offer the listing as the next step of a selection that failed:

1. the legend of `list`, for each source, which is written when there is a row;
2. the caution that `list --json` writes on standard error, for each source;
3. the help of `get`;
4. the errors of `get` for no selection, for a `--key` that is too short or matches nothing, for a `--file` that matches nothing, and for a tab without a record.

The caution and the legend SHALL describe the rows of their source: rows of the cache have an address without its query, and rows of the `WebKitPDFs` folders have a file name, which different PDFs can share. The error for no selection SHALL name `save-pdf` as well. The error for a `--file` that matches nothing SHALL name `pdf-cache list --source webkit-pdfs`, and that it shows the newest 50 files unless `--limit` is given. A tab selection that finds no record, or several, SHALL name `save-pdf`, which saves what the tab holds. A key prefix that matches several SHALL ask for a longer prefix. The note about bodies that were not considered SHALL say that `pdf-cache list` does not show them.

#### Scenario: a tab selection that cannot decide

- **WHEN** a tab selection finds no cached record, or several
- **THEN** the error names `save-pdf`, and does not tell the caller to pick a row

##### Example: no record

- **GIVEN** a tab that shows `https://e.org/a.pdf`, and an empty cache
- **WHEN** `pdf-cache get` runs with a flag for that tab
- **THEN** the error contains `not tied to any tab`, `the same URL there can be a different PDF` and `safari-browser save-pdf`

##### Example: two records

- **GIVEN** two cached PDFs with the URL of the tab
- **WHEN** `pdf-cache get` runs with a flag for that tab
- **THEN** the error says `Nothing here says which one the tab displays`, and names `save-pdf`

#### Scenario: a key prefix that matches several

- **WHEN** `--key AAAAAAAA` matches two PDFs
- **THEN** the error asks for a longer `--key` prefix, and does not name `save-pdf`

##### Example: two keys with one start

- **GIVEN** cached PDFs whose keys start with `AAAAAAAA1` and `AAAAAAAA2`
- **WHEN** `pdf-cache get out.pdf --key AAAAAAAA` runs
- **THEN** the error says `Re-run with a longer --key prefix naming one of them.`

#### Scenario: the listing says what a row is for

- **WHEN** `pdf-cache list` writes rows, with or without `--json`, or an error of `get` names the listing
- **THEN** the text says that a row is not tied to any tab and that it is for a PDF a person identifies

##### Example: what list writes

| `list` with one PDF | Standard error |
| --- | --- |
| `--source cache`, with and without `--json` | says `not tied to any tab` and `the same URL can be a different PDF` |
| `--source webkit-pdfs`, with and without `--json` | says `not tied to any tab` and `files with one name can be different PDFs`, and does not speak of a URL |

##### Example: errors that name the listing

| `pdf-cache get out.pdf` with | The error |
| --- | --- |
| nothing | says `not tied to any tab`, and names `save-pdf` |
| `--key abc` | says `not tied to any tab` |
| `--key AAAAAAAA`, which no PDF has | says `not tied to any tab` |
| `--source webkit-pdfs --file nope.pdf` | says `not tied to any tab`, and names `pdf-cache list --source webkit-pdfs` |

---
### Requirement: URLs are shown without query or fragment

The query and fragment SHALL be located among Unicode scalars, so that a combining mark after `?` or `#` cannot hide them. Every URL the command itself prints — in list rows, JSON, `get` output, and its own error messages — SHALL be shown with its query and fragment removed, and through `URLText.redactURL`, so without credentials or path parameters. An address SHALL NOT be cut, because its end is the file name. File names inside the `WebKitPDFs-*` folders and filesystem paths are not reduced: rows and errors escape odd characters in them, and JSON has them as they are (they are local file names, and `--file` needs the actual name, or `<folder>/<name>`); they are not URLs. Errors raised by the shared tab resolution when a tab flag matches no tab or several tabs (`documentNotFound`, `ambiguousWindowMatch`) list the URLs of open tabs as they do for every command; they are not produced by this command and are outside this requirement. Matching SHALL use the complete URL as specified in "A tab selection maps to a record by exact URL"; only display is reduced. The JSON field `has_query` SHALL say whether a query was removed.

#### Scenario: a signed URL is listed

- **WHEN** a cached record's request URL is `https://cdn.example.org/f.pdf?X-Signature=abc`
- **THEN** the row and the JSON show `https://cdn.example.org/f.pdf` and `has_query` is true
- **AND** the string `X-Signature` appears nowhere in the output

#### Scenario: an error names a URL

- **WHEN** a tab selection has no match and the tab's URL is `https://cdn.example.org/f.pdf?X-Signature=abc`
- **THEN** the error names `https://cdn.example.org/f.pdf` and does not contain the query

#### Scenario: an address holds a secret outside the query

- **WHEN** a cached record's request URL has credentials or path parameters
- **THEN** rows, candidates, JSON, what `get` prints and its error for a tab without a record do not show them, and a tab is still matched by its whole URL

##### Example: a session id and a password

| Request URL | Shown | `has_query` |
| --- | --- | --- |
| `https://pub.example/x;jsessionid=SECRET/main.pdf?sig=SECRET` | without `SECRET` | true |
| `https://user:SECRET@pub.example/main.pdf` | without `SECRET` | false |
| `https://e.org/a.pdf?sig=SECRET#page=2` | `https://e.org/a.pdf`, with no mark where the query was | true |

##### Example: matching uses the whole address

- **GIVEN** a cached PDF of `https://pub.example/x;jsessionid=AB/main.pdf`
- **WHEN** the tab shows that address, or the one with `jsessionid=CD`
- **THEN** the first selects the PDF and the second matches nothing

##### Example: two long addresses

- **GIVEN** two addresses of more than 300 characters that differ only in their last part, `alpha.pdf` and `beta.pdf`
- **WHEN** they are shown
- **THEN** each is shown to its end, and they differ
