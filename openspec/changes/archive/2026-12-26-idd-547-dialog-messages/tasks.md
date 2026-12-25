## 1. The changes

- [x] 1.1 A dialog that is gone before the press is reported as gone (requirement: Scoped reporting and handoff); verified by `testADialogThatIsGoneBeforeThePressIsReportedAsGone`
- [x] 1.2 A session that is not at the console (requirement: Stable scoped inspection); verified by `testALockedScreenIsReportedBeforeAMissingWindow`
- [x] 1.3 The error of the click stays the timeout, and the advice is always given (requirement: Upload file via file dialog); verified by `testADialogThatIsSeenAfterTheClickHasALineAndTheTimeoutStays`
- [x] 1.4 A target window that is not in the list (requirement: A dialog in another window after a timeout); verified by `testTheLookItselfFindsTheDialogBesideAWindowThatDoesNotAnswer`
- [x] 1.5 A page window that calls itself a dialog (requirement: A dialog in another window after a timeout); verified by `testAPageWindowThatCallsItselfADialogIsNotNamed`
- [x] 1.6 A reader that stays busy (requirement: A dialog in another window after a timeout); verified by `testTheLookEndsWhileTheReaderStaysBusy`
- [x] 1.7 `get source` looks at no window (requirement: A dialog in another window after a timeout); verified by `testGetSourceLooksAtNoWindow`
- [x] 1.8 Two windows with one id (requirement: A dialog in another window after a timeout); verified by `testTwoWindowsWithOneIdAreNotAllWindows`
- [x] 1.9 The look after a timeout is an exception (requirement: Complete global scanner); verified by `testADialogThatTwoWindowsListCountsOnce`
- [x] 1.10 A tab bar is told by its role and its subrole, and a toolbar inside a dialog belongs to it (requirement: Complete global scanner); verified by `testAToolbarInsideADialogIsPartOfIt`
- [x] 1.11 The clean-up steps by name (requirement: Background target hint after failure); verified by `testACleanUpThatTimesOutDoesNotReadAsAFailedCommand`
