## MODIFIED Requirements

### Requirement: The file is published through the verified path

The decoded bytes SHALL be published with `PDFCacheOutput.writeVerified`. It SHALL write them to a temporary file in the destination's folder that only the user can read (mode `0600` and no access-control-list entries, both before the first byte), require the `%PDF-` header and readable pages of that file, and then rename it to the destination. No other copy SHALL be written, in the temporary folder of the system or elsewhere. An existing destination SHALL be refused unless `--force` is given, also when it appears during the transfer. On failure the temporary file SHALL be removed, no destination SHALL be created, and a file that was at the destination SHALL be kept, with `--force` too. When the temporary file cannot be removed, the error SHALL keep the original reason and name the file and its folder. An existing destination, and a destination whose parent is not a folder, SHALL be refused before the bytes are transferred when that can be seen. A destination inside Safari's cache folder SHALL be refused by comparing paths. The command SHALL NOT open or list that folder or anything else in Safari's container, unless the caller names a destination inside it: without Full Disk Access that is another application's data, and touching it can raise a permission dialog.

#### Scenario: an existing destination

- **WHEN** `out.pdf` exists and `--force` is not given
- **THEN** the command fails before any in-page fetch and `out.pdf` is unchanged

##### Example: --force and a PDF that cannot be read

- **GIVEN** a file `old.pdf` with the text `old`
- **WHEN** bytes that begin with `%PDF-` and hold no page are published to `old.pdf` with `--force`
- **THEN** the command fails, `old.pdf` still holds `old`, and it is the only file in its folder

#### Scenario: the file before it has its name

- **WHEN** the bytes are written and verified, and not yet renamed
- **THEN** they are in a file with mode `0600` in the destination's folder

##### Example: an existing destination

- **GIVEN** a file `out.pdf` with the text `old`, and `--force`
- **WHEN** the new file is verified and not yet renamed
- **THEN** `out.pdf` still holds `old`, and afterwards it holds the PDF and is the only file in its folder

#### Scenario: bytes that are not a PDF

- **WHEN** the bytes read do not start with `%PDF-`
- **THEN** the command fails with an error that does not name the temporary file, no file appears at the destination, and no temporary file remains in its folder

#### Scenario: no access to Safari's cache folder

- **WHEN** the process cannot read Safari's cache folder and the destination is elsewhere
- **THEN** the file is published and that folder was not opened
