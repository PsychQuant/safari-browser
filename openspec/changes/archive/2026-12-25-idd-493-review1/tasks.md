## 1. The changes

- [x] 1.1 The tab of a check, and a check that cannot be asked (requirement: Checks of a step); verified by `testACheckAsksInTheTabOfItsStep, testACheckThatCannotBeAskedEndsTheRunToo`
- [x] 1.2 A check compares byte for byte (requirement: Checks of a step); verified by `testACheckComparesTheTextByteForByte`
- [x] 1.3 No secret in a message, a note or an argument, through `script run` as a whole (requirement: Secrets of a script); verified by `testAMessageOfACheckQuotesNoSecret, testASecretIsInNoArgumentOfAProcessAndInNoOutput`
- [x] 1.4 A step with a secret does what its command does (requirement: Secrets of a script); verified by `testAStepWithASecretDoesWhatItsCommandDoes`
- [x] 1.5 What only the values show stops a run before its first step (requirement: Parameters of a script); verified by `testAValueThatCannotWorkStopsTheRunBeforeItsFirstStep`
- [x] 1.6 `script run` adds no wait of its own (requirement: Explicit exemptions and wrapper ownership); verified by `testExplicitWaitAndEmptyBatchHaveNoAdditionalSleep`
