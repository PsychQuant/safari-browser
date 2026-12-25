## 1. The changes

- [x] 1.1 A js step warns about a hidden page (requirement: `js` step result semantics match the CLI); verified by `testAStepSaysThatThePageIsHidden`
- [x] 1.2 A tab that is gone has the name that was given (requirement: `js` step result semantics match the CLI); verified by `testAStepNamesTheTabThatIsGoneAsTheCommandDoes`
- [x] 1.3 A step with a secret says which tab it took in the end (requirement: `js` step result semantics match the CLI); verified by `testAStepWithASecretSaysWhichTabItTookInTheEnd`
- [x] 1.4 What the code threw, and the newlines at the ends (requirement: `js` step result semantics match the CLI); verified by `testAStepFailsAsTheCommandDoes`
