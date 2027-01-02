## MODIFIED Requirements

### Requirement: One representation per snapshot

The page SHALL return only the requested output representation. A valid inline reply SHALL be decoded once, whatever its length, and SHALL need no further call to the page. Empty or malformed replies retain the targeted chunk fallback.

#### Scenario: One scan fits the inline budget

- **WHEN** a text or JSON snapshot with or without --page fits inline only in the requested format
- **THEN** the page is scanned once and all element references remain available.

#### Scenario: A large snapshot that Safari returns

- **WHEN** a snapshot is longer than one part of a read in parts, and Safari returns it in one answer
- **THEN** the page is called once and scanned once, and nothing is stored in it
- **AND** with `--profile` that call goes to the window of the profile, also when a window of another profile is in front

#### Scenario: A large snapshot that does not come back, under a profile

- **WHEN** `snapshot --profile Work` gets an empty answer because the snapshot is too long, and the window in front belongs to another profile
- **THEN** every call of the read in parts goes to the window of `Work`, the whole snapshot is printed, and nothing is left in the page
