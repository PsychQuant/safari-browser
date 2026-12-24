## MODIFIED Requirements

### Requirement: E2E navigation test

The system SHALL verify that `open` navigates to a URL and `get url` returns the correct URL.

The check drives a real Safari, so it runs only when a person asks for it, with `RUN_E2E=1`.

#### Scenario: Open and verify URL

- **WHEN** E2E test runs `safari-browser open <test-page> --foreground` then `safari-browser get url`
- **THEN** the returned URL contains the test page path
