## MODIFIED Requirements

### Requirement: Upload file via file dialog

The system SHALL use the native macOS file dialog by default when Accessibility permission is granted. When Accessibility permission is NOT granted, the system SHALL automatically fall back to JS DataTransfer injection with a stderr warning.

The native file dialog path SHALL:
1. Use clipboard paste (`Cmd+V`) instead of `keystroke` for path input
2. Save and restore the user's clipboard content before and after the paste
3. Use `repeat until exists` polling instead of fixed `delay` for all dialog state transitions
4. Use `AXDefault` button attribute to click the confirm button (locale-independent), with `keystroke return` as fallback

The `--js` flag SHALL force JS DataTransfer regardless of permission state. The `--native` and `--allow-hid` flags SHALL be kept for backward compatibility.

When using the `--js` path, the system SHALL check `window.location.href` every 10 chunks (not every chunk) to detect page navigation, comparing only the portion before the `#` fragment. On navigation detection, the system SHALL clean up the chunk buffer before aborting. The error SHALL show the old and new URLs redacted as the requirement "URLs of tabs in targeting errors, warnings and navigation notes are shown without query or fragment" says, and SHALL say so when the two look the same once redacted.

Each `--js` upload SHALL collect its chunks in a buffer of its own in the page, a slot as the js-execution requirement on result slots describes it, so that uploads on one page at the same time do not read, empty or remove each other's chunks. Before the file is put in the field, the system SHALL check that all of it reached the page; when a part is missing, the command SHALL fail and leave the field as it was. The buffer SHALL be removed when the upload ends, also when it fails, as long as the page answers. A buffer that stays, because a call timed out or the process was killed, is reclaimed as any other slot is.

#### Scenario: Upload with Accessibility permission

- **WHEN** user runs `safari-browser upload "input[type=file]" "/path/to/file"` and Accessibility permission is granted
- **THEN** the system uses native file dialog with clipboard path input, completing in under 2 seconds of keyboard control

#### Scenario: Upload without Accessibility permission

- **WHEN** user runs `safari-browser upload "input[type=file]" "/path/to/file"` and Accessibility permission is NOT granted
- **THEN** the system falls back to JS DataTransfer with a stderr message indicating how to enable native upload via System Settings

#### Scenario: Clipboard preserved during upload

- **WHEN** user has text "important data" in clipboard and runs upload
- **THEN** after upload completes, the clipboard contains "important data" (restored)

#### Scenario: JS upload detects navigation

- **WHEN** user runs `safari-browser upload --js "input" "/path"` and navigates away during chunking
- **THEN** the system removes its chunk buffer from the page and aborts with an error message showing the old and new URLs without their query strings (ignoring fragment differences)
- **AND** when the two URLs look the same once redacted, the message says that they differ in a part that is not shown

#### Scenario: Two uploads on one page at the same time

- **WHEN** a second `upload --js` to another field of the page starts while the first one is still sending its chunks
- **THEN** each field holds the file of its own upload, complete
- **AND** neither upload leaves a buffer in the page

##### Example: Two files of 300,000 bytes

- **GIVEN** a page with two file fields, a file of 300,000 letters A and a file of 300,000 letters B
- **WHEN** the scripts of the upload of B run between those of the upload of A
- **THEN** the first field holds 300,000 letters A and the second field holds 300,000 letters B
