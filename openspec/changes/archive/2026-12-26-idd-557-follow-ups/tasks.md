## 1. The changes

- [x] 1.1 The log is for its owner alone (requirement: Captured file log writers retain their owned append sink); verified by `testDaemonStartMakesTheLogForItsOwnerAlone`
- [x] 1.2 A log that others may read is changed (requirement: Captured file log writers retain their owned append sink); verified by `testALogThatIsThereIsForItsOwnerAlone`
- [x] 1.3 exec says that each step looks for the window itself (requirement: Shared target resolution); verified by `testExecSaysThatEachStepLooksForTheWindowItself`
- [x] 1.4 The message of a step that wrote nothing on stderr (requirement: Exec subprocess stderr delivery); verified by `testTheMessageOfAFailedStepLeavesOutWhatWasSaidBeforeTheError`
- [x] 1.5 The errors of the pacing flags (requirement: Explicit environment policy); verified by `testFlagsThatCannotBeUsedFailBeforeTheCommand`
- [x] 1.6 Two ends of an address (requirement: Daemon log redaction); verified by `testAnAddressInAResultLosesWhatCanBeACredential`
- [x] 1.7 A run restores the file before it releases the lock (requirement: (no change of a requirement)); verified by `scripts/stamp-version-test.sh`
