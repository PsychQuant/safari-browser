## 1. The changes

- [x] 1.1 The line of exec names what shows the ids (requirement: Shared target resolution); verified by `testExecSaysThatEachStepLooksForTheWindowItself`
- [x] 1.2 The log has no access list (requirement: Captured file log writers retain their owned append sink); verified by `testAnAccessListOfTheFolderIsNotThatOfTheLog`
- [x] 1.3 daemon start makes the log for its owner alone (requirement: Captured file log writers retain their owned append sink); verified by `testDaemonStartMakesTheLogForItsOwnerAlone`
- [x] 1.4 The errors of the pacing flags; the record of the first change had another name for the test (requirement: none; the test is that of the first change); verified by `testAFlagThatCannotBeUsedStopsBeforeTheCommand`
- [x] 1.5 A step with its own pacing keeps the numbers of the run (requirement: none; the mark of the test); verified by `testAStepCanHaveItsOwnPacing`
