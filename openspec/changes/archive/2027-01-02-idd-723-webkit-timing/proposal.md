## Why

The WebKit integration test for a controlled 404 reported a failure in three of fourteen runs on 97ae76cf (#723). A request seen by the local server can lack its resource timing entry when the page handles the response.

## What Changes

Capture the actual resource timing evidence in the test page. Verify both the verdict and the message against that evidence, and verify the worker and server observations independently. Cover timing records that are absent at the time of failure with a deterministic fixture.

## Non-Goals

No change to fetching, timing, retry policy, or output in the application.

## Capabilities

### Modified Capabilities

- `save-pdf` — verification of the reported service worker verdict on a controlled 404.

## Impact

Tests/SafariBrowserTests/TabPDFWebKitTests.swift and Tests/SafariBrowserTests/TabPDFReaderTests.swift.
