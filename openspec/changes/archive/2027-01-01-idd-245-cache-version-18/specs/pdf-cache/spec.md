## MODIFIED Requirements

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
