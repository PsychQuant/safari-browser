## 1. The changes

- [x] 1.1 A tab that gives no answer was not clicked (requirement: The click goes to the marked tab); verified by `testATabThatAnswersNothingWasNotClicked`
- [x] 1.2 What the page says about the selector is the error (requirement: The click goes to the marked tab); verified by `testASelectorThatThePageRefusesIsAnError`
- [x] 1.3 A window without an id is counted once (requirement: The click goes to the marked tab); verified by `testAWindowWithoutAnIdIsNotCountedWithinTheProfileTwice`
- [x] 1.4 A second look when the tab leaves the pattern before the mark (requirement: The click goes to the marked tab); verified by `testATabThatLeavesThePatternBeforeTheMarkIsLookedUpOnceMore`
- [x] 1.5 The mark of a script in the daemon, with `--url` (requirement: Daemon-spanning marker); verified by `testAScriptThatTheDaemonRunsMarksTheTabOfTheURLFlag`
- [x] 1.6 The error names the window of the profile (requirement: The marker stays with one tab); verified by `testWithAProfileAloneTheMarkerIsTakenOffInItsWindow`
