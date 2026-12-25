## 1. The changes

- [x] 1.1 `get source` checks the window of its own tab after a timeout (requirement: A dialog in another window after a timeout); verified by `testGetSourceLooksAtNoWindow`
- [x] 1.2 A toolbar that is read late (requirement: A dialog in another window after a timeout); verified by `testAPageWindowThatCallsItselfADialogIsNotNamed`
- [x] 1.3 The time of a look while the reader is busy (requirement: A dialog in another window after a timeout); verified by `testTheLookEndsWhileTheReaderStaysBusy`
