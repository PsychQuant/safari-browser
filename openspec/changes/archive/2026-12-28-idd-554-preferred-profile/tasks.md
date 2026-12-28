## 1. The setting

- [x] 1.1 The variable, then the file (requirement: Where the preferred profile is set); verified by `testTheVariableWinsOverTheFile`, `testATestReadsNoSettingOfThePerson`
- [x] 1.2 A command without the flag uses it (requirement: A command without --profile uses the preferred one); verified by `testTheFlagWinsOverTheSetting`, `testAClickGoesToTheWindowOfThePreferredProfile`
- [x] 1.3 No window of the profile (requirement: A preferred profile without a window stops the command); verified by `testWithoutAWindowOfThePreferredProfileNothingIsDone`
- [x] 1.4 A setting that is broken (requirement: A setting that cannot be used stops the command); verified by `testAFileThatCannotBeUsedIsNoMissingFile`, `testASettingThatCannotBeUsedStopsOnlyWhatNeedsIt`, `testAFileThatIsBrokenStopsTheCommandBeforeSafariIsAsked`

## 2. Commands that need more

- [x] 2.1 Scripts, on both paths (requirement: A script keeps to one profile); verified by `testAStepThatNamesATabGetsTheProfileOfTheRun`, `testExecSendsTheProfileOnBothPaths`
- [x] 2.2 A new window (requirement: open --new-window under a preferred profile); verified by `testANewWindowSaysWhereTheProfileComesFrom`
- [x] 2.3 The PDF cache (requirement: pdf-cache under a preferred profile); verified by `testPDFCacheKeepsToTheTabsOfThePreferredProfile`
- [x] 2.4 What is set (requirement: config shows what is set); verified by `testConfigSaysWhatIsSetAndWhere`
