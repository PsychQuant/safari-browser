## 1. The changes

- [x] 1.1 A js step goes on or stops as the command when the current tab is not known, and writes no note about its window (requirement: `js` step result semantics match the CLI); verified by `testAStepGoesOnOrStopsAsTheCommandDoesWhenTheCurrentTabIsNotKnown`
- [x] 1.2 A step with a secret says which tab it took in the end (requirement: `js` step result semantics match the CLI); verified by `testAStepWithASecretSaysWhichTabItTookInTheEnd`
- [x] 1.3 js, wait and save-pdf name a tab that is gone with the window id at command start (requirement: Window number resolved to its id at command start); verified by `testAStepNamesTheTabThatIsGoneAsTheCommandDoes`
