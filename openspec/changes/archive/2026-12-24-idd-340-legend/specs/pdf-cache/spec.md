## MODIFIED Requirements

### Requirement: The listing is for a person who identifies a PDF

A row of `pdf-cache list` is not tied to any tab, and its URL has no query, so a row with the URL of a tab can be a different PDF. This closed list of places SHALL say that a row is not tied to any tab and that it is for a PDF a person identifies, and none SHALL offer the listing as the next step of a selection that failed:

1. the legend of `list`, for each source, which is written when there is a row;
2. the caution that `list --json` writes on standard error, for each source;
3. the help of `get`;
4. the errors of `get` for no selection, for a `--key` that is too short or matches nothing, for a `--file` that matches nothing, and for a tab without a record.

The caution and the legend SHALL describe the rows of their source: rows of the cache have an address without its query, and rows of the `WebKitPDFs` folders have a file name, which different PDFs can share. The error for no selection SHALL name `save-pdf` as well. The error for a `--file` that matches nothing SHALL name `pdf-cache list --source webkit-pdfs`. A tab selection that finds no record, or several, SHALL name `save-pdf`, which saves what the tab holds. A key prefix that matches several SHALL ask for a longer prefix. The note about bodies that were not considered SHALL say that `pdf-cache list` does not show them.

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
