## 1. The changes

- [x] 1.1 Each flag stands for its variable (requirement: Explicit environment policy); verified by `testEachFlagStandsForItsVariable`
- [x] 1.2 A mistyped flag is told which flags there are (requirement: Explicit environment policy); verified by `testAFlagThatCannotBeUsedStopsBeforeTheCommand`
- [x] 1.3 The waits of the steps are measured (requirement: Explicit environment policy); verified by `testTheStepsOfAScriptWaitAsTheRunOrTheStepSays`
- [x] 1.4 A number that a paced step cannot use stops the script before its first step (requirement: Explicit environment policy); verified by `testANumberThatAPacedStepCannotUseStopsBeforeTheFirstStep`
- [x] 1.5 A step runs the program file that runs (requirement: Daemon-routed execution when available); verified by `test_the_steps_run_the_program_that_runs_whatever_it_was_called`
