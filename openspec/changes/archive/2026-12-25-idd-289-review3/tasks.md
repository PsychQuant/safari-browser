## 1. The changes

- [x] 1.1 The refusal of mcp, the error about the numbers and the help say what the requirement says (requirement: Explicit environment policy); verified by `testAFlagThatCannotBeUsedStopsBeforeTheCommand`
- [x] 1.2 The check before the first step also counts for a run with off (requirement: Explicit environment policy); verified by `testANumberThatAPacedStepCannotUseStopsBeforeTheFirstStep`
- [x] 1.3 The scenarios about an older daemon leave out a paced step (requirement: Daemon-routed execution when available); verified by `testAScriptWithAPacedStepDoesNotRunInTheDaemon`
