## ADDED Requirements

### Requirement: The listing is for a person who identifies a PDF

A row of `pdf-cache list` is not tied to any tab, and its URL has no query, so a row with the URL of a tab can be a different PDF. Text that names the listing SHALL say so and SHALL NOT offer it as the next step of a selection that failed. This holds for the legends, a caution on standard error with `--json`, the help of `get`, and the errors for no selection and for a tab without a record. A tab selection that finds no record, or several, SHALL name `save-pdf`, which saves what the tab holds. A key prefix that matches several SHALL ask for a longer prefix. The note about bodies that were not considered SHALL say that `pdf-cache list` does not show them.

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

- **WHEN** `pdf-cache list` runs, with or without `--json`, or `pdf-cache get` gets no selection
- **THEN** the text says that a row is not tied to any tab and that it is for a PDF a person has identified

##### Example: legend, caution and refusal

- **GIVEN** any cache
- **WHEN** the legend, the caution of `--json`, and the error for no selection are printed
- **THEN** each contains `not tied to any tab`

## MODIFIED Requirements

### Requirement: URLs are shown without query or fragment

The query and fragment SHALL be located among Unicode scalars, so that a combining mark after `?` or `#` cannot hide them. Every URL the command itself prints — in list rows, JSON, `get` output, and its own error messages — SHALL be shown with its query and fragment removed, and through `URLText.redactURL`, so without credentials or path parameters and with a long address cut. File names inside the `WebKitPDFs-*` folders and filesystem paths are not reduced, only printed with odd characters escaped (they are local file names, and `--file` needs the actual name, or `<folder>/<name>`); they are not URLs. Errors raised by the shared tab resolution when a tab flag matches no tab or several tabs (`documentNotFound`, `ambiguousWindowMatch`) list the URLs of open tabs as they do for every command; they are not produced by this command and are outside this requirement. Matching SHALL use the complete URL as specified in "A tab selection maps to a record by exact URL"; only display is reduced. The JSON field `has_query` SHALL say whether a query was removed.

#### Scenario: a signed URL is listed

- **WHEN** a cached record's request URL is `https://cdn.example.org/f.pdf?X-Signature=abc`
- **THEN** the row and the JSON show `https://cdn.example.org/f.pdf` and `has_query` is true
- **AND** the string `X-Signature` appears nowhere in the output

#### Scenario: an error names a URL

- **WHEN** a tab selection has no match and the tab's URL is `https://cdn.example.org/f.pdf?X-Signature=abc`
- **THEN** the error names `https://cdn.example.org/f.pdf` and does not contain the query

#### Scenario: an address holds a secret outside the query

- **WHEN** a cached record's request URL has credentials or path parameters
- **THEN** rows, candidates and JSON do not show them, and a tab is still matched by its whole URL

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

---
### Requirement: The WebKitPDFs source is opt-in

`--source webkit-pdfs` SHALL switch `list` and `get` to the PDF files directly inside `WebKitPDFs-*` folders under `~/Library/Containers/com.apple.Safari/Data/tmp/`, identified by name and by the folder that holds them. The default source SHALL be the network cache. The command SHALL NOT create these folders or files, SHALL NOT press "Open with Preview" or any other control to make them appear, and SHALL NOT fall back from one source to the other. `get --source webkit-pdfs` SHALL require `--file <name>` or `--file <folder>/<name>`; a name without a folder that is present in more than one folder SHALL fail and list the folders. The name after the slash is compared as a name without a folder is, and only a file that the scan listed can match.

#### Scenario: the source is not switched automatically

- **WHEN** a tab selection finds no cached record and a `WebKitPDFs-*` folder holds a PDF of the same name
- **THEN** the command fails with no match and does not read the folder

#### Scenario: same name in two folders

- **WHEN** `--source webkit-pdfs --file a.pdf` finds `a.pdf` in two folders
- **THEN** the command fails, lists both folders, and names `--file <folder>/<name>` as the next step, not `--key`, which this form refuses

##### Example: the refusal

- **GIVEN** `a.pdf` in `WebKitPDFs-A` and in `WebKitPDFs-B`
- **WHEN** `--source webkit-pdfs --file a.pdf` runs
- **THEN** the error contains `--file <folder>/<name>` and does not contain `--key`

#### Scenario: folder and name select one

- **WHEN** `--file` names a folder and a name that were listed
- **THEN** that file is selected; a folder that was not listed, or a path with `..`, matches nothing

##### Example: which file is selected

| `--file`, with `a.pdf` in both folders | Result |
| --- | --- |
| `WebKitPDFs-B/a.pdf` | the file in `WebKitPDFs-B` |

##### Example: a name that a row escapes

- **GIVEN** `Paper —  Final.pdf`, with a dash and two spaces, in both folders
- **WHEN** `--file` gets the folder that the row shows and the actual name
- **THEN** that file is selected

##### Example: what matches nothing

| `--file`, with `a.pdf` in `WebKitPDFs-A` only | Result |
| --- | --- |
| `WebKitPDFs-B/a.pdf` | no match |
| `../WebKitPDFs-A/a.pdf` | no match |
| `WebKitPDFs-A/../WebKitPDFs-A/a.pdf` | no match |
| `/a.pdf` | no match |
