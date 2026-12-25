## 1. The changes

- [x] 1.1 `exec` ends with 1 when a step failed, with and without the daemon (requirement: Error handling and abort semantics); verified by `testExecDoesNotEndWellWhenAStepFailed`
- [x] 1.2 `snapshot` prints no password (requirement: Scan interactive elements and assign refs); verified by `testThePasswordIsInNoFormOfTheOutput`
- [x] 1.3 The suggested command has the selector and the file in single quotes (requirement: Upload command preserves 10 MB JS hard cap under targeting flags); verified by `testTheSuggestedCommandNamesTheFileAndNothingElse`
- [x] 1.4 The script of a file dialog does not run in a test that did not ask for it (requirement: No tab in front); verified by `testInATestTheScriptOfAFileDialogDoesNotRun`
- [x] 1.5 `upload --native --profile` clicks and raises the window of that profile (requirement: No tab in front); verified by `testTheFileDialogOfAProfileIsForAWindowOfThatProfile`
- [x] 1.6 A window that is not there is an error before anything is said about the keyboard (requirement: No tab in front); verified by `testTheUploadDialogIsForThePageInFrontOnlyWithoutATarget`
- [x] 1.7 A marked tab whose window was closed (requirement: Ephemeral marker default); verified by `testAMarkedTabIsLookedForInItsWindowWhenNoTabIsInFront`
- [x] 1.8 The title of a marked tab that moved after its client left (requirement: A request whose client is gone is cancelled); verified by `testTheMarkedTabThatMovedGetsItsTitleBackAfterTheClientLeft`
- [x] 1.9 The tests of `open` say themselves which Space is the current one; verified by `testAPageOfAFrontWindowInAnotherSpaceIsNotPassedOverInSilence`
