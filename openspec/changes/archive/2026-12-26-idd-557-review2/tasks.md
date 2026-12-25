## 1. The changes

- [x] 1.1 A wait for a time does not count (requirement: Shared target resolution); verified by `testExecSaysThatEachStepLooksForTheWindowItself`
- [x] 1.2 daemon start changes a log that is there, also when the daemon ends early (requirement: Captured file log writers retain their owned append sink); verified by `testDaemonStartMakesTheLogForItsOwnerAlone`
