## 1. The changes

- [x] 1.1 What `script show` and `script save` print (requirement: Saving, listing and showing scripts); verified by `testShowPrintsTheFileAndSaysWhereItIs`
- [x] 1.2 A value with a minus sign and a captured value behind it (requirement: Parameters of a script); verified by `testAValueThatCannotWorkStopsTheRunBeforeItsFirstStep`
- [x] 1.3 What the secrecy of a value does not cover: `snapshot` (requirement: Secrets of a script); verified by `none; a text`
- [x] 1.4 The tab of `after` when the step failed for want of a value (requirement: Checks of a step); verified by `testAfterAStepThatFailedForWantOfAValueTheTabOfTheStepIsAsked`
- [x] 1.5 The result array after a step that failed, as an Example (requirement: Error handling and abort semantics); verified by `testAStepThatFailsEndsTheRunOrIsFollowedByTheNext`
- [x] 1.6 A script with a check is not sent to the daemon, also with only a `before` (requirement: Daemon-routed execution when available); verified by `testAScriptWithACheckIsNotSentToTheDaemon`
