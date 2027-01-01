## ADDED Requirements

### Requirement: UTF-8 file size diagnostic

A successful js --output SHALL report the file size in UTF-8 bytes on stderr.

#### Scenario: Non-ASCII JavaScript output

- **WHEN** a result contains Han characters, combining marks and emoji
- **THEN** the file contains the original bytes, stdout stays empty and the diagnostic agrees with the file size.
