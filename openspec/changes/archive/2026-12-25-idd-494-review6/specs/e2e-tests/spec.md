## MODIFIED Requirements

### Requirement: E2E navigation test

The system SHALL verify that `open` navigates to a URL and `get url` returns the correct URL.

No executable check: the requirement is about `Tests/e2e-test.sh` itself, which drives a real Safari and is run by a person.

#### Scenario: Open and verify URL

- **WHEN** E2E test runs `safari-browser open <test-page> --foreground` then `safari-browser get url`
- **THEN** the returned URL contains the test page path
