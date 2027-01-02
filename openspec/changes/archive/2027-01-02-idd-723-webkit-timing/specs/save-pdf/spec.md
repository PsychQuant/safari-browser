## ADDED Requirements

### Requirement: Verify a controlled PDF failure against its timing evidence

The WebKit test for a controlled 404 SHALL verify the reported service worker verdict against the resource timing entries available to the page at the time of the read. It SHALL independently verify the worker event, the server request, and refusal without permission.

#### Scenario: The 404 precedes the timing entry

- **WHEN** the controlled fetch returns 404 and no matching resource timing entry is available to the read
- **THEN** the test requires HTTP 404 with the verdict `unconfirmed` and the corresponding diagnostic, even if the test server logged a worker event

#### Scenario: Timing records the worker

- **WHEN** a matching resource timing entry has a positive worker start at the time the 404 is processed
- **THEN** the test requires the verdict `seen` and the corresponding diagnostic
