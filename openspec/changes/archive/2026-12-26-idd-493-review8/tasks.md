## 1. The changes

- [x] 1.1 A child can have the null device (requirement: A script reaches Safari with its characters as they are); verified by `testTheNullDeviceIsAStreamLikeAnyOther`
- [x] 1.2 A program is started as Foundation starts it (requirement: A script reaches Safari with its characters as they are); verified by `testAChildIsStartedAsFoundationStartsIt`
- [x] 1.3 No step of a run with a secret goes to the daemon (requirement: Secrets of a script); verified by `testASecretIsInNoArgumentOfAProcessAndInNoOutput`
- [x] 1.4 The process of a step is told to keep away from the daemon (requirement: Secrets of a script); verified by `testTheProcessOfAStepKeepsAwayFromTheDaemon`
- [x] 1.5 `${raw:name}` of a parameter in a check or in `if` (requirement: Parameters of a script); verified by `testAScriptWhoseParametersCannotWorkIsRefused`
- [x] 1.6 What each `script` command writes (requirement: Running a script); verified by `testTheCommandsWriteToTheRightPlace`
