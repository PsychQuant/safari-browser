## 1. The changes

- [x] 1.1 A reference in `cmd` and one that stands where no value can are refused when the script is read (requirement: Parameters of a script); verified by `testAScriptWhoseParametersCannotWorkIsRefused`
- [x] 1.2 The names of the parameters are in the error, and an empty value is none (requirement: Parameters of a script); verified by `testAMissingOrWrongParameterStopsTheRunBeforeItsFirstStep`
- [x] 1.3 A script that is a link to nothing is an error (requirement: Finding a script); verified by `testANameIsLookedForInTheProjectAndThenInThePersonalFolder`
- [x] 1.4 A folder that is a link to nothing is an error (requirement: Saving, listing and showing scripts); verified by `testTheListFollowsALinkAndSaysWhenAFolderCannotBeRead`
- [x] 1.5 What a check compares, and an empty answer (requirement: Checks of a step); verified by `testACheckComparesTheTextByteForByte`
- [x] 1.6 A step with a secret waits when pacing is on (requirement: Secrets of a script); verified by `testAStepWithASecretWaitsWhenPacingIsOn`
- [x] 1.7 The marker of the environment (requirement: Running a script); verified by `testTheMarkerOfTheEnvironmentIsNotAppliedAndThatIsSaid`
