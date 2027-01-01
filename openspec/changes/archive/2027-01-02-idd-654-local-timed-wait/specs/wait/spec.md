## ADDED Requirements

### Requirement: Local fixed-duration waits

The local exec dispatcher MAY perform a simple valid millisecond wait without a child. Traced runs, targets and other shapes SHALL retain normal dispatch.

#### Scenario: Local fixed-duration waits

- **WHEN** an untraced script waits a fixed number of milliseconds without a target
- **THEN** its output stays empty and all surrounding step checks and cancellation behavior remain in force.
