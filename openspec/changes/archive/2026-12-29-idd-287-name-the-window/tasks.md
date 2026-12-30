## 1. Several windows need a target

- [x] 1.1 The question and the refusal (requirements: Several windows need a target, Fail-closed on user-visible ambiguity, Target document selection via CLI flags, Backward compatibility with existing scripts); verified by `testEachCommandWithoutATargetIsStopped`, `testATargetOrOneWindowIsEnough`, `testWithoutAnAnswerNothingIsDone`, `testARefusalIsNotTakenBackWhenAWindowCloses`
- [x] 1.2 `open`, `tab` and `tabs` (requirements: Open URL in new tab, Open URL in new window, List all tabs, Switch to tab by index); verified by `testEachCommandWithoutATargetIsStopped`, `testOpenStaysInThePreferredProfile`
- [x] 1.3 A new command has to say which kind it is; verified by `testEveryCommandIsInOneOfTheLists`
- [x] 1.4 The error; verified by `testTheErrorListsTheWindowsAndNothingOfTheirPages`, `testTheErrorAdvisesWhatTheCommandTakes`
- [x] 1.5 The steps of a script; verified by `testAStepIsStoppedForItself`
