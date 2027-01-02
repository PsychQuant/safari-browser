## 1. Code

- [x] 1.1 The answer of the daemon is read once, into its text and its rows; tests for each answer that is no array
- [x] 1.2 `StepResult.hasError(in:)`, `StepResult.decodeRows`, `PreferredProfile.note(afterResults json:of:)` and `DaemonDispatch.stepsToRun` are deleted, and PacingFlagTests asks `checkedSteps`

## 2. Behaviour that the specifications did not say

- [x] 2.1 Test for the example "one condition at two steps" (Conditional step execution via `if:` expressions), in `exec` and in a script with a name
- [x] 2.2 Test for the example "three steps" (--tab alias deprecation)
- [x] 2.3 The requirement "Script execution" and its capability `performance-scripts` are removed
