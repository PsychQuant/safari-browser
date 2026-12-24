## 1. The changes

- [x] 1.1 A note when no window is open any more (requirement: What the person is looking at stays); verified by `testWhenACommandWithoutATargetGoesOn`
- [x] 1.2 What the channel says about a command that was stopped (requirement: Return command output); verified by `testTheChannelSaysWhyACommandFailed`
- [x] 1.3 The exception for old scripts (requirement: Backward compatibility with existing scripts); verified by `testAChangeWithoutATargetIsStoppedAndSaysHowToNameTheTab`
- [x] 1.4 Each flag of the help, and each place that hands on whether something is shown (requirement: What the person is looking at stays); verified by `testTheHelpOfEachFlagSaysToAskThePerson, testNoOtherPlaceInTheSourceBringsAnythingForward`
