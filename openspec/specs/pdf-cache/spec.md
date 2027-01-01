# pdf-cache Specification

## Purpose

從 Safari 的 WebKit 網路快取取出使用者已載入的 PDF：只讀檔案，不送任何請求，也不需要人按任何按鈕。取出必須明確指定要哪一份；對應不到或對應到多份時停止並列出候選，不猜。

## Requirements

### Requirement: The command reads only the WebKit network cache and sends no request

`pdf-cache` SHALL obtain PDF bytes only by reading files under Safari's WebKit network cache, or, when `--source webkit-pdfs` is given, files under Safari's `WebKitPDFs-*` temporary folders. It SHALL NOT issue any network request, SHALL NOT navigate, reload, or evaluate JavaScript in any tab, and SHALL NOT press or otherwise drive any Safari control. It SHALL NOT require Safari to be running, except that `get` with a tab-targeting flag reads the target tab's URL through the existing target resolution.

#### Scenario: no request is made

- **WHEN** `safari-browser pdf-cache get out.pdf --key 0123abcd` runs
- **THEN** the command reads the cache and writes `out.pdf` without contacting any host and without running any script in Safari

#### Scenario: Safari not running

- **WHEN** Safari is not running and `pdf-cache list` runs
- **THEN** the command lists the cache contents without launching Safari

---
### Requirement: Retrieval requires an explicit selection

`pdf-cache get` SHALL act only on a selection the caller states. The selection forms are a closed list of three; no other input SHALL be treated as a selection, and none SHALL be inferred from similarity to these:

1. a tab-targeting flag: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window` or `--window-id` (each with or without `--tab-in-window`), `--document`, or `--tab`;
2. `--key <prefix>`;
3. `--source webkit-pdfs` with `--file <name>` or `--file <folder>/<name>`.

When no selection is given, the command SHALL fail before reading the cache and before creating any file. When more than one selection form is given, the command SHALL fail with a usage error. `--first-match` alone is not a selection. `pdf-cache get` SHALL refuse `--profile` with a usage error: it reads the default profile's network cache only, a named profile keeps its own store that is not read, and matching a named profile's tab URL against the default store could copy the default profile's version of the same URL. `pdf-cache list` SHALL say, when it finds nothing, that it read the default profile's network cache. The command SHALL NOT choose the newest, the largest, or the only PDF on the caller's behalf.

#### Scenario: nothing selected

- **WHEN** `safari-browser pdf-cache get out.pdf` runs with no selection flag
- **THEN** the command fails naming the three selection forms
- **AND** `out.pdf` does not exist afterwards and the cache was not read

##### Example: what the error names

- **GIVEN** any cache
- **WHEN** `safari-browser pdf-cache get out.pdf` runs
- **THEN** the error contains `--key <prefix>`, `--file <folder>/<name>` and a tab flag, and no file was written

#### Scenario: a profile is refused

- **WHEN** `safari-browser pdf-cache get out.pdf --profile Work` runs, with or without a selection
- **THEN** the command fails with a usage error that says only the default profile's cache is read, before any read

The flag is the only way the command is told about a profile whose cache to read. A preferred profile (capability `preferred-profile`, #554) is refused in the same way when a tab is the selection. A tab chosen with `--url`, `--window`, `--window-id`, `--tab` or `--document` can still belong to a named profile, and its URL is then looked up in the default profile's cache. The name of a window is the only sign of its profile, and it is no proof: a page title can look the same, and the default profile can have a name in front too. So when the name of the tab's window begins as a named profile's does, the command SHALL write one warning to stderr before it reads the cache, and SHALL refuse nothing for it. The warning SHALL say that only the default profile's cache is read, that a PDF found there can be another sign-in's copy, that finding none says nothing about this tab, and that `save-pdf` saves what the tab shows; it SHALL NOT print the name. The name SHALL be read in the same script as the address, so that it is the name of the window the address came from. When the name cannot be read, there SHALL be no warning and no error. A tab without an address SHALL count as one with an empty address, with and without the daemon; the name SHALL NOT be taken for it.

#### Scenario: two selection forms

- **WHEN** `safari-browser pdf-cache get out.pdf --url plaud --key 0123abcd` runs
- **THEN** the command fails with a usage error before any read

#### Scenario: only one PDF is cached

- **WHEN** the cache holds exactly one PDF and `pdf-cache get out.pdf` runs with no selection
- **THEN** the command still fails; it does not select that PDF

#### Scenario: the window of the tab looks like a named profile's

- **WHEN** `safari-browser pdf-cache get out.pdf --url example.org` runs and the name of the tab's window begins with a profile
- **THEN** one warning is on stderr, and the command goes on as without it

##### Example: a hit and a miss

- **GIVEN** a tab whose window looks like a named profile's
- **WHEN** its address has a cached PDF, and when it has none
- **THEN** both runs warn once; the first writes the file and the second fails with no match

##### Example: how the window is read

- **GIVEN** a window without a profile in its name, and a window named `Work — Tab 1` with two tabs
- **WHEN** the tab is chosen by address, by window number, by window id, by document number, or with `--first-match` among several
- **THEN** only a tab of the second window counts, its background tab included, also when the windows change places before the read; a name that cannot be read counts as none

##### Example: a tab without an address

- **GIVEN** a tab without an address in the window named `Work — Tab 1`
- **WHEN** it is read, also through a daemon, which hands on an answer without white space at its ends
- **THEN** the address is empty and the window counts as one with a profile

---
### Requirement: A tab selection maps to a record by exact URL

For a tab-targeting selection, the command SHALL read the target tab's URL through the existing target resolution (which fails closed on an ambiguous match), remove the URL fragment, and compare the result to each cached record's request URL by bytes (UTF-8), with no normalization of scheme, host, path, port, or query and no Unicode canonical equivalence: text that differs only in how a character is encoded does not match. When zero records match, the command SHALL fail and SHALL say that the tab's URL has no cached PDF, with the URL shown as required by "URLs are shown without query or fragment", and, when the cache also holds PDF bodies that were not considered (a record that cannot be read, a body that is only a byte range, a record that does not describe its body), SHALL say how many, because the one meant may be among them. It does not list candidates: with nothing matching there are none, and `pdf-cache list` shows what is cached. When more than one record matches, the command SHALL fail and SHALL list every matching candidate (key prefix, partition, size, time) and SHALL NOT choose one. `--key` SHALL match the record file name by case-insensitive prefix of at least 8 hexadecimal characters and SHALL fail on zero or more than one match.

#### Scenario: one record matches

- **WHEN** the target tab's URL is `https://example.org/a.pdf#page=3` and exactly one cached PDF record has request URL `https://example.org/a.pdf`
- **THEN** that record is selected

#### Scenario: the query differs

- **WHEN** the target tab's URL is `https://example.org/a.pdf?x=1` and the only cached record has request URL `https://example.org/a.pdf`
- **THEN** the command fails with no match; it does not fall back to the record without the query

#### Scenario: the same URL in two partitions

- **WHEN** two cached PDF records in different partitions have the same request URL as the target tab
- **THEN** the command fails and lists both candidates
- **AND** neither is written

#### Scenario: key prefix too short

- **WHEN** `--key 0123` is given
- **THEN** the command fails with a usage error stating the 8-character minimum

---
### Requirement: Retrieval writes a verified copy atomically

`pdf-cache get` SHALL open the source read-only and SHALL NOT modify it. It SHALL require the source's first five bytes to be `%PDF-`. It SHALL write the bytes to a temporary file created exclusively, with mode `0600` exactly (whatever the umask) and no access-control-list entries (a folder can hand down an inheritable one that grants other users access independently of the mode bits; the entries are removed before any byte is written; between the file's creation and that removal it holds whatever ACL it inherited, and a user the folder's ACL lets write could hold a descriptor opened in that instant, which is outside the threat model), in the destination's directory; when the source is a cached body, verify that the number of bytes copied equals the body length its record gave (a body replaced after the scan with another length is refused as a record that disagrees; one of the same length is not detected); verify that CoreGraphics opens it as a PDF with at least one page and that every page's entry in the page tree can be read (content streams and images are not decoded, so a document whose page tree is intact but whose content is damaged passes); and then publish it by renaming it onto the destination path. The command SHALL NOT replace the file it is copying from: when the destination is that file, whether by the same path, a symbolic link, or a hard link (the same device and inode), it SHALL fail before writing. When the destination exists, the command SHALL fail unless `--force` is given. On any failure the command SHALL leave no file at the destination that it created and no temporary file; when a temporary file cannot be removed (a folder can allow creating a file and deny removing it), the error SHALL keep the original reason and SHALL say that the staged file was left and where. The destination's directory SHALL already exist. The destination text SHALL be split at its last `/` as plain text and SHALL NOT be standardised, expanded or resolved by anything but the kernel when the folder is opened: `..` after a symbolic link, a leading `~` and a trailing `/` mean what they mean to `cp` (a literal `~` is a folder named `~`; a destination ending in `/`, `.` or `..` names no file and is refused). A destination inside Safari's own cache folder, or inside the temporary folder the chosen PDF came from, SHALL be refused with or without `--force`, compared by the folders' canonical paths so that a symbolic link or another spelling does not get past it. The same-file check SHALL be made again immediately before the forced rename. The folder SHALL be opened once, and the temporary file, the verification, the publication, and the cleanup SHALL all refer to that opened folder and to the file that was written, not to paths resolved again; the verification SHALL read the file that was written, and the publication SHALL fail when the staging name no longer refers to it (a check of the file's identity, not of its bytes: what keeps another user from writing to the staged file is that it is owner-only). When the file system cannot refuse to replace an existing file in one step, a copy without `--force` SHALL fail saying so. (The command defends against mistakes and stale state, not against another process of the same user rewriting the destination folder while it runs.) On success it SHALL print one line, or with `--json` one object, giving the destination path, the size, the page count, and where the PDF came from (the key and the URL shown as required by "URLs are shown without query or fragment", or the folder and file name).

#### Scenario: verified copy published

- **WHEN** the selected record's body is a readable PDF and the destination does not exist
- **THEN** the destination exists with mode `0600`, its bytes equal the body, and no temporary file remains

#### Scenario: not a PDF

- **WHEN** the selected record's body does not start with `%PDF-`
- **THEN** the command fails and creates nothing

#### Scenario: unreadable PDF

- **WHEN** the body starts with `%PDF-` but CoreGraphics cannot read a page from it
- **THEN** the command fails, the destination is unchanged, and no temporary file remains

#### Scenario: the destination is the source

- **WHEN** `--force` is given and the destination is the cached file being copied, or a symbolic link or hard link to it
- **THEN** the command fails and the cached file keeps its content, inode, and permissions

#### Scenario: the destination is inside Safari's own folders

- **WHEN** `--force` is given and the destination is any file inside the cache folder (another entry's record, a `Blobs/` link, through a symbolic link to the folder) or inside the chosen PDF's temporary folder
- **THEN** the command fails with a message naming that it is Safari's folder, and nothing there changes

#### Scenario: the destination text is resolved by the kernel

- **WHEN** the destination is `link/../x.pdf` and `link` is a symbolic link into another folder
- **THEN** the file is written where `cp` would write it, and the file the literal text would name is not touched, with or without `--force`

#### Scenario: an inherited ACL

- **WHEN** the destination folder carries an inheritable ACL entry that grants other users access
- **THEN** the published copy has no ACL entry and mode `0600`

#### Scenario: destination exists

- **WHEN** the destination already exists and `--force` is not given
- **THEN** the command fails and the existing file is unchanged

#### Scenario: a destination that appears while verifying

- **WHEN** without `--force`, the destination is created by another process after the early existence check and before publication
- **THEN** the command fails with the destination-exists error, the other process's file is unchanged, and no temporary file remains

#### Scenario: the staged copy is replaced

- **WHEN** the staging name is pointed at another file after verification and before publication
- **THEN** nothing is published and neither the destination nor a temporary file remains

#### Scenario: a symbolic link as the destination

- **WHEN** the destination is a symbolic link (to a file, to a folder, or dangling) and `--force` is given
- **THEN** the symbolic link itself is replaced and what it pointed at is unchanged
- **AND** without `--force` the destination is reported as existing

#### Scenario: force replaces

- **WHEN** the destination exists and `--force` is given and the copy verifies
- **THEN** the destination is replaced by the verified copy in one rename

---
### Requirement: The listing shows PDFs only

`pdf-cache list` SHALL list only records whose body is a regular file that starts with `%PDF-`, and SHALL decide that by reading no more than the first five bytes of each body. A body file or record file that is not a regular file (a folder, or a symbolic link) SHALL NOT be used: a body is skipped without failing the scan, and a record is unreadable. A record whose key carries a byte range holds part of a resource, not a document: it SHALL NOT be listed or selected, `list` SHALL note their number on stderr, and `get --key` naming one SHALL say that it holds only a byte range. Each row SHALL show the first 12 characters of the record key, the partition (or `-` when empty), the request URL as required by "URLs are shown without query or fragment", the body size, and the record's modification time in local time. Rows SHALL be ordered newest first and limited by `--limit` (default 50, a positive integer). `--json` SHALL print an array whose objects carry the full `key`, `partition`, `url`, `has_query`, `size`, and `modified` (ISO 8601); with `--source webkit-pdfs` the objects carry `file`, `folder`, `size`, and `modified`. Explanatory text SHALL go to stderr and rows to stdout. When no PDF is cached, the command SHALL exit successfully with an explanatory note on stderr and, with `--json`, `[]` on stdout.

#### Scenario: default limit

- **WHEN** the cache holds 80 PDFs and `pdf-cache list` runs
- **THEN** 50 rows are printed, newest first

#### Scenario: no PDFs

- **WHEN** the cache holds no PDF
- **THEN** stdout is empty (or `[]` with `--json`), stderr says none were found, and the exit status is 0

#### Scenario: non-PDF bodies are not read further

- **WHEN** the cache holds thousands of non-PDF bodies
- **THEN** the command reads at most five bytes of each and lists none of them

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

---
### Requirement: The cache layout is validated and unsupported layouts fail closed

The command SHALL accept only the cache version directories `Version 17` and `Version 18`, whose records were checked on a real cache (#210, #245), and SHALL read the newer one when both exist: WebKit writes only the newest that it knows. The failure classes below are a closed list of five; each SHALL fail with a message naming what was seen, and none SHALL be reinterpreted as a missing PDF:

1. the WebKit cache folder does not exist;
2. neither directory exists (the message lists the `Version *` directories that do, and names `save-pdf` for a PDF a tab is showing);
3. a record selected for use does not begin with `uint32 version` of 17 or 18, then the strings partition, `Resource`, and identifier, then the range (`0xFFFFFFFF` for none, otherwise a string) and a 20-byte hash whose hexadecimal form equals the record's file name (case-insensitive) where that name is exactly 40 ASCII hexadecimal characters, each string being `uint32 length`, one byte `is8Bit`, and the characters (UTF-16LE when `is8Bit` is 0), with each string at most 65536 characters and no unpaired surrogate in a 16-bit string, or it is truncated;
4. PDF bodies exist and none of their records parse under class 3;
5. the folder of the version has no `Records` folder and is not a store WebKit has never written to (the message lists what it does hold, naming only entries whose names are plain (ASCII letters, digits, space, `.`, `_` and `-`, at most 64 characters) and counting the rest). A store that holds only an empty `Blobs` folder and `salt` has never been written to and is an empty cache, not class 5.

A record that fails class 3 while others parse SHALL be left out of `list` output and counted in a stderr note; `get --key` on it SHALL fail. A record that parses but does not describe the body file beside it (its body length, read at 76 bytes after the key hash, differs from the file's size, or it ends before that field) is left out and counted in its own stderr note, and `get --key` on it fails saying that Safari was probably writing or replacing it; this is not a failure class of the run. Folders under `Records/` whose names are not hashes are skipped and counted, never named. Names on disk that are not plain in that sense are never printed.

#### Scenario: another version directory

- **WHEN** the cache folder contains `Version 19` and neither `Version 17` nor `Version 18`
- **THEN** the command fails naming `Version 19`
- **AND** the message names `safari-browser save-pdf <path>` for a PDF a Safari tab is showing

#### Scenario: which version is read

- **WHEN** the cache folder contains versions that are known
- **THEN** the newest of them is read, and no other

##### Example: folders and what is read

| Folders | Read |
| ------- | ---- |
| `Version 17` | `Version 17` |
| `Version 18` | `Version 18` |
| `Version 17`, `Version 18`, `Version 19` | `Version 18` |

#### Scenario: drifted record layout

- **WHEN** every PDF body's record fails the leading-field check
- **THEN** the command fails as an unsupported layout rather than reporting that there are no PDFs

#### Scenario: no Records folder

- **WHEN** the folder of the version holds no `Records` folder
- **THEN** the command fails as an unsupported layout and lists what the folder does hold
- **AND** it does not report that no PDF is cached

#### Scenario: a body whose name is not a cache key

- **WHEN** a body that starts with `%PDF-` has a file name that is not exactly 40 ASCII hexadecimal characters (for example one carrying `?sig=…`, or a ligature that upper-cases to hexadecimal letters)
- **THEN** it is counted with the unreadable records, its name is not printed anywhere, and it cannot be selected
- **AND** when no PDF body has a valid name and record, the command fails as an unsupported layout

#### Scenario: a hash that is not the file name

- **WHEN** a record's bytes after the range do not equal its own file name
- **THEN** the record is treated as unreadable under class 3 and is not trusted

#### Scenario: a partial body

- **WHEN** a record whose key carries a byte range has a body that starts with `%PDF-`
- **THEN** it is not listed and not selectable, and `list` notes on stderr how many such bodies it left out
- **AND** when it is the only PDF body in the cache, the listing is empty rather than a layout error

#### Scenario: one unreadable record

- **WHEN** one of three PDF records fails the leading-field check
- **THEN** `list` prints the other two and notes on stderr that one record was not readable

---
### Requirement: The WebKitPDFs source is opt-in

`--source webkit-pdfs` SHALL switch `list` and `get` to the PDF files directly inside `WebKitPDFs-*` folders under `~/Library/Containers/com.apple.Safari/Data/tmp/`, identified by name and by the folder that holds them. The default source SHALL be the network cache. The command SHALL NOT create these folders or files, SHALL NOT press "Open with Preview" or any other control to make them appear, and SHALL NOT fall back from one source to the other. `get --source webkit-pdfs` SHALL require `--file <name>` or `--file <folder>/<name>`; a name without a folder that is present in more than one folder SHALL fail and list the folders. The name after the slash is compared as a name without a folder is, and only a file that the scan listed can match.

#### Scenario: the source is not switched automatically

- **WHEN** a tab selection finds no cached record and a `WebKitPDFs-*` folder holds a PDF of the same name
- **THEN** the command fails with no match and does not read the folder

#### Scenario: same name in two folders

- **WHEN** `--source webkit-pdfs --file a.pdf` finds `a.pdf` in two folders
- **THEN** the command fails, lists both folders, and names `--file <folder>/<name>` as the next step, not `--key`, which this form refuses; it says that files with one name can be different PDFs, and that a person has to say which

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

---
### Requirement: Access failures keep their cause

Reading the cache folder SHALL preserve the failing call's errno, for the open and for every lookup inside it; a folder that can be listed but not searched is a permission failure and never an empty listing, whatever its entries are named. An entry that is gone (`ENOENT`, `ENOTDIR`) between listing and reading is not a failure: the cache evicts while Safari runs, and a body that is gone is not a PDF body. Sizes and times come from the same lookup that decided the entry is a regular file; a failed lookup is never replaced by a size of zero or a missing date. `EACCES` and `EPERM` SHALL be reported as a Full Disk Access requirement with the guidance the other local-data commands give for the binary's signing state; other errors SHALL be reported with their own errno text and SHALL NOT be reported as a permission problem or as a missing PDF.

#### Scenario: no Full Disk Access

- **WHEN** opening the cache folder fails with `EPERM`
- **THEN** the command fails with the Full Disk Access guidance for the current code-signing state

---
### Requirement: pdf-cache names save-pdf when a tab has no cached copy

When `pdf-cache get` with a tab flag finds no cached record, its error SHALL add a line naming `safari-browser save-pdf`. `pdf-cache` SHALL NOT call it or read the tab's bytes.

#### Scenario: no cached record for the tab

- **WHEN** `pdf-cache get out.pdf --url "example.org/a.pdf"` finds no matching record
- **THEN** the error names `save-pdf`, and no JavaScript is evaluated

---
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
