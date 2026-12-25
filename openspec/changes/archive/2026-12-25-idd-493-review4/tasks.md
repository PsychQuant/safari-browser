## 1. The changes

- [x] 1.1 `after` decides also after a step that failed (requirement: Checks of a step); verified by `testAfterAStepThatFailedTheNextOneRunsOnlyWhenTheChangeIsThere`
- [x] 1.2 A place that cannot be looked into, and an empty `--dir` (requirement: Finding a script); verified by `testAPlaceThatCannotBeLookedIntoIsAnError`
- [x] 1.3 The names that `before` has, and a pattern with a comment at its end (requirement: Parameters of a script); verified by `testAScriptWhoseParametersCannotWorkIsRefused`
- [x] 1.4 The arguments of `osascript`, read from its own process (requirement: Secrets of a script); verified by `testAScriptWithASecretReachesOsascriptOnItsStandardInput`
- [x] 1.5 The tab that gets the secret (requirement: Secrets of a script); verified by `testAStepWithASecretDoesWhatItsCommandDoes`
- [x] 1.6 A secret whose line breaks an input took out (requirement: Secrets of a script); verified by `testASecretWithLineBreaksIsFoundAsAStepOrAPageGivesItBack`
