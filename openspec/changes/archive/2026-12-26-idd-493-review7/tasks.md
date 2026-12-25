## 1. The changes

- [x] 1.1 A step is run by the program that is running (requirement: Running a script); verified by `testAStepIsRunByTheProgramThatRunsAndNotByWhatItsNameLeadsTo`
- [x] 1.2 A child has the usual handling of signals (requirement: none; as before #566); verified by `testAChildOutsideMCPDoesNotIgnoreWhatItsParentIgnores`
- [x] 1.3 The error names both folders (requirement: Finding a script); verified by `testANameIsLookedForInTheProjectAndThenInThePersonalFolder`
- [x] 1.4 What `script run` writes to stderr (requirement: Running a script); verified by `testTheCommandsWriteToTheRightPlace`
- [x] 1.5 The address in the note of a step (requirement: Secrets of a script); verified by `testAnAddressIsShortenedAfterTheSecretIsTakenOut`
