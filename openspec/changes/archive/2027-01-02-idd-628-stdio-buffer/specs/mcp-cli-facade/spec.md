## ADDED Requirements

### Requirement: Coalesced input consumption

The reader SHALL consume coalesced frames in order without rebuilding the unread tail per frame.

#### Scenario: Coalesced input consumption

- **WHEN** a burst contains many tiny frames and a split final frame
- **THEN** the caller retains independent data and the size limit still applies to each frame.
