## 1. The flags

- [x] 1.1 Flags in front of the command set the pacing of one run and win over the variables (requirement: Explicit environment policy); verified by `testTheFlagIsForOneRunAndWinsOverTheVariable`
- [x] 1.2 A flag that cannot be used stops before the command and says why; verified by `testAFlagThatCannotBeUsedStopsBeforeTheCommand`

## 2. Scripts

- [x] 2.1 A step can have its own pacing, and the process of a step gets that of the run (requirement: Step object schema); verified by `testAStepCanHaveItsOwnPacing` and, with the real binary, `test_flags_and_step_pacing_reach_the_children`
- [x] 2.2 A script with a paced step does not go to the daemon, which refuses one that comes anyway; verified by `testAScriptWithAPacedStepDoesNotRunInTheDaemon`
