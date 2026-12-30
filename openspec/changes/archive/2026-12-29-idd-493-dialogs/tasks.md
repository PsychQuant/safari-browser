## 1. The dialog of a step

- [x] 1.1 The three things and the press (requirement: A dialog of a step); verified by `testTheButtonIsPressedWhileTheStepRunsAndTheNextStepFollows`, `testNothingIsPressedWhenOneOfTheThreeIsAnother`, `testTheHeadingCanBeInAnyLanguage`, `testTheDialogIsJudgedAgainJustBeforeThePress`, `testADialogThatIsAnotherEndsTheRunAtOnce`, `testTheCommandGetsTheTabThatIsLookedAt`, `testNothingIsPressedWhenTheWindowShowsAnotherTabByThen`
- [x] 1.2 What ends the run; verified by `testWhatEndsTheRunWithoutAPress`, `testAStepWhoseTabIsNotShownIsNotRun`, `testASecondDialogIsNotAnswered`, `testTheErrorOfTheStepIsThatOfTheStep`, `testAStepThatFailsWithADialogOpenEndsTheRun`, `testAStepThatFailsJustBeforeThePress`, `testATargetThatIsNotFoundEndsTheRun`
- [x] 1.3 What a script may say (requirement: Step object schema); verified by `testADialogThatCannotBeMeantIsRefused`, `testTheThreeCanHaveValues`, `testANamedScriptKnowsTheNamesInADialog`
- [x] 1.4 No daemon for the whole script; verified by `testAScriptWithADialogDoesNotGoToTheDaemon`
