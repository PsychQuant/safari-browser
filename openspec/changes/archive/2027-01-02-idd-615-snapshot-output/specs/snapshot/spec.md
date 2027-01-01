## ADDED Requirements

### Requirement: One representation per snapshot

The page SHALL return only the requested output representation. A valid inline reply SHALL be decoded once. Empty or malformed replies retain the targeted chunk fallback.

#### Scenario: One scan fits the inline budget

- **WHEN** a text or JSON snapshot with or without --page fits inline only in the requested format
- **THEN** the page is scanned once and all element references remain available.
