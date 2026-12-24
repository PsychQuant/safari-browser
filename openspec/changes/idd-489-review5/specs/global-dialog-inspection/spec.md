## MODIFIED Requirements

### Requirement: Shared bounded worker
Global dialog reads SHALL wait at most 800 ms for inspection and SHALL share one in-flight AX worker allowance with the existing 95 ms entry probes. A busy allowance SHALL return unknown without queueing. The one exception is the look at all windows after a timeout, of the requirement "A dialog in another window after a timeout" in `blocking-dialog-probe`: it waits for the allowance within its 800 ms, and it reads a window that it could not read whole a second time. Late results SHALL remain isolated from subsequent calls.

No executable check: the exception added here points at the other requirement, whose examples test the wait and the second reading.

#### Scenario: A provider remains blocked
- **WHEN** an AX read exceeds the global deadline and a second global or entry probe arrives
- **THEN** the first caller returns incomplete within its waiting budget and the second returns unknown without creating another worker.
