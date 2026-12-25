## 1. The changes

- [x] 1.1 A secret with line breaks is recognised (requirement: Secrets of a script); verified by `testASecretWithLineBreaksIsFoundAsAStepOrAPageGivesItBack`
- [x] 1.2 A secret in a check or beside a captured value is refused before the first step (requirement: Parameters of a script); verified by `testAValueThatCannotWorkStopsTheRunBeforeItsFirstStep`
- [x] 1.3 A reference in `cmd` is refused (requirement: Parameters of a script); verified by `testAScriptWhoseParametersCannotWorkIsRefused`
- [x] 1.4 A step with a secret does what its command does: warnings, time limits, words (requirement: Secrets of a script); verified by `testAStepWithASecretDoesWhatItsCommandDoes`
- [x] 1.5 The list follows a link and says when a folder cannot be read (requirement: Saving, listing and showing scripts); verified by `testTheListFollowsALinkAndSaysWhenAFolderCannotBeRead`
- [x] 1.6 The exit code of a run (requirement: Running a script); verified by `testTheExitCodeSaysWhetherAStepEndedTheRun`
- [x] 1.7 The tab that the check of a `documents` step asks in (requirement: Checks of a step); verified by `testACheckAsksInTheTabOfItsStep`
