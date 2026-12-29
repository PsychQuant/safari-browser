## 1. The changes

- [x] 1.1 An error of a handler is printed as without the daemon (requirement: An error of the daemon reads as it does without it); verified by `testAnErrorOfAHandlerReadsAsItDoesWithoutTheDaemon`
- [x] 1.2 Nothing is sent to a socket of another user (requirement: IPC trust model — filesystem permissions only); verified by `testNothingIsSentToASocketOfAnotherUser`
- [x] 1.3 `js` and `wait` say that a window number stays a position (requirement: Window number resolved to its id at command start); verified by `testJSAndWaitSayThatTheWindowNumberStaysAPosition`
- [x] 1.4 The message of a failed step (requirement: Exec subprocess stderr delivery); verified by `testTheMessageOfAFailedStepLeavesOutWhatWasSaidBeforeTheError`
