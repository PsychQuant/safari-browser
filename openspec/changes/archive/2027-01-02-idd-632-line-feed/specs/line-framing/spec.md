## ADDED Requirements

### Requirement: Bounded line feed search

Frame readers and validators SHALL find the first LF in the supplied Data slice and return its absolute index without scanning outside that slice.

#### Scenario: Bounded line feed search

- **WHEN** the underlying storage has LF before or after the visible slice or contains zero bytes
- **THEN** a match is reported only at the first in-slice LF and empty input returns nil.
