## 1. The changes

- [x] 1.1 A run in the daemon whose window has no id is not marked (requirement: Shared target resolution); verified by `testAMarkedDaemonRunThatCannotReadTheIDStaysOnThePosition`
- [x] 1.2 A list without ids (requirement: The click goes to the marked tab); verified by `testATabOfAWindowWithoutAnIdIsNotMarked`
- [x] 1.3 Which tab a click follows (requirement: Window number resolved to its id at command start); verified by `testTheClickGoesToTheTabThatWasMarked`
