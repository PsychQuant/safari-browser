## 1. The changes

- [x] 1.1 One function runs the code of `js` and of a `js` step (requirement: `js` step result semantics match the CLI); verified by `testAStepAnswersAsTheCommandDoes`
- [x] 1.2 A step fails as the command does (requirement: `js` step result semantics match the CLI); verified by `testAStepFailsAsTheCommandDoes`
- [x] 1.3 Code that takes the page elsewhere (requirement: `js` step result semantics match the CLI); verified by `testAStepThatNavigatesHasNoValueAndSaysSo`
- [x] 1.4 The list of the known differences no longer has the code of a `js` step (requirement: Daemon-routed execution when available); verified by none; a text
