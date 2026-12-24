## 1. Scripts

- [x] 1.1 The message of a failed step starts with its error (requirement: Exec subprocess stderr delivery); verified by `testTheMessageOfAFailedStepStartsWithItsError`
- [x] 1.2 `exec` writes no note about a window number that is read again (requirement: Window number resolved to its id at command start); verified by `testExecLeavesTheNoteToWhoeverReadsTheIdAgain`

## 2. The daemon

- [x] 2.1 An error of a handler has the text for people (requirement: An error of the daemon reads as it does without it); verified by `testAnErrorOfAHandlerReadsAsItDoesWithoutTheDaemon`
- [x] 2.2 The CLI does not talk to a socket of another user (requirement: IPC trust model — filesystem permissions only); verified by the same test
- [x] 2.3 The advice names the program that is running (requirement: Client requires a capability before sending a request that needs it); verified by `testTheAdviceNamesTheProgramThatIsRunning`
