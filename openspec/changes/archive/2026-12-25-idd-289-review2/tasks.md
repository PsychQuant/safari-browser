## 1. The changes

- [x] 1.1 Number flags count when only the variable turns pacing on (requirement: Explicit environment policy); verified by `testTheFlagIsForOneRunAndWinsOverTheVariable`
- [x] 1.2 The help of mcp is shown with a pacing flag, and the errors about numbers name what the requirement says (requirement: Explicit environment policy); verified by `testAFlagThatCannotBeUsedStopsBeforeTheCommand`
- [x] 1.3 The check of the numbers before the first step counts the flags of the run (requirement: Explicit environment policy); verified by `testANumberThatAPacedStepCannotUseStopsBeforeTheFirstStep`
- [x] 1.4 The scenarios about the daemon leave out a paced step (requirement: Daemon-routed execution when available); verified by `testAScriptWithAPacedStepDoesNotRunInTheDaemon`
