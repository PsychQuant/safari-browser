## 1. The findings of the review

- [x] 1.1 The profile of the run in the environment of each step (requirement: A script keeps to one profile); verified by `testTheProcessOfAStepGetsTheProfileOfTheRun`, `testAChildReadsWhatItWasHanded`, `testTheDaemonGetsTheProfileAsAFlag`, `testAStepKeepsToThePreferredProfile`
- [x] 1.2 No tab for `pdf-cache get` (requirements: pdf-cache under a preferred profile, Retrieval requires an explicit selection); verified by `testPDFCacheTakesNoTabUnderAPreferredProfile`
- [x] 1.3 What cannot be used (requirement: A setting that cannot be used stops the command); verified by `testAFileThatCannotBeUsedIsNoMissingFile`
- [x] 1.4 Where the profile is set, also for a step and an empty list (requirement: A preferred profile without a window stops the command); verified by `testAStepThatFindsNothingSaysWhereTheProfileIsSet`, `testWithoutAWindowOfThePreferredProfileNothingIsDone`
- [x] 1.5 The daemon and the MCP server (requirement: Where the preferred profile is set); verified by `testAHostDoesNotPutItsSettingOnTheCommandsOfOthers`
