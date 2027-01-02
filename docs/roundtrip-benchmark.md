# Measuring Safari round trips

From the repository root build the CLI with `swift build`. Run
`swift scripts/benchmark-roundtrips.swift` for the offline call-count and event-order tests.
Pass `--webkit-test` to run the same synthetic page in an off-screen WKWebView, including
the event counts and the one call of a long content. It exercises the JS through a simulated
bridge and leaves the user's Safari windows alone. URL-based reads keep their existing
re-resolution steps if another tab can take over the match. The off-screen fixture stays
on one tab throughout.

`--transport-test` starts a private daemon and persistent MCP server. It checks the MCP
catalog and a fixed delay, verifies direct and daemon routing with an empty script,
and fetches the synthetic page locally over IPv4 loopback without opening Safari.
Direct CLI calls use a separate name because an existing socket opts a command into the daemon.

Only pass `--live` with explicit permission to open a Safari window in a clear GUI session.
Use a dedicated test profile. Allow Apple events and JavaScript ahead of time. The runner serves
a synthetic page on IPv4 loopback with a unique path and refuses to close a changed window.
Repeat once with a few tabs and once with many tabs. Keep the same tab population for each pair of builds.
Set SAFARI_BROWSER_BIN to each release binary in turn. An unconfirmed fixture must be inspected manually.

Use `--live --trace` separately for attribution. The first sample is shown apart from seven
rotated repetitions. The failure rate covers those seven attempts only. First-sample
success is reported separately. Times and individual trace span durations are in
milliseconds. Do not sum nested spans. Selector counters
count fixture DOM calls, not Apple events. Phase counts include only trace records available
to that transport. An absent trace cannot be interpreted as zero calls. Failure of an action
or loss of fixture identity stops the run to avoid replay. No raw command output is reported.

## Decisions

- A simple lookup and fill share one evaluation. A click retains a second evaluation after scrolling,
  with an independent tab guard and an element token.
- URL waits accept `--poll-ms 100...500` with a 500 ms default. The 100 and 200 ms settings trade
  more read requests for shorter detection intervals. JavaScript waits retain their cadence.
  With a virtual clock and a navigation 250 ms after the initial read, the 100, 200 and
  500 ms intervals detect the change at 300, 400 and 500 ms after 4, 3 and 2 URL reads
  respectively. All three resolve the target once. These are deterministic scheduling
  examples without transport time. See `testURLDetectionLatencyAndReadCountOnTheSameTimeline`.
- Keep the separate marked visibility probe for numeric `get count` (#709).
  On macOS, `osascript -e 'return 3.0'` prints `3.0`, whereas
  NSAppleScript's result descriptor stringValue for the same script is `3`.
  A text envelope in JavaScript loses that distinction. AppleScript coercion is also locale-sensitive.
  The existing tests in PageVisibilityTests and SilentPageTests check the numeric and stale-mark paths.
  Do not guess the representation or re-run a selector to make the output look right.
