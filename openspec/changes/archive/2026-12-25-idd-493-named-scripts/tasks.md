## 1. The library

- [x] 1.1 Places and names (requirement: Finding a script); verified by `testANameIsLookedForInTheProjectAndThenInThePersonalFolder`
- [x] 1.2 Saving, listing and showing (requirement: Saving, listing and showing scripts); verified by `testAScriptIsCheckedBeforeItIsSavedAndNothingIsReplacedUnasked` and `testTheListNamesThePlaceTheDescriptionAndTheParameters`

## 2. A run

- [x] 2.1 Parameters (requirement: Parameters of a script); verified by three tests in `NamedScriptTests`
- [x] 2.2 Secrets (requirement: Secrets of a script); verified by `testASecretIsInNoArgumentOfAProcessAndInNoOutput` and `testAScriptWithASecretReachesOsascriptOnItsStandardInput`
- [x] 2.3 The end of a run (requirement: Running a script); verified by `testARunThatStoppedEndsWithAnError`
- [x] 2.4 Checks of a step (requirement: Checks of a step); verified by `testAStepRunsOnlyAfterItsCheckAndTheNextOnlyAfterTheReadBack`
