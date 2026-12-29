## 1. The changes

- [x] 1.1 Which windows count as being in this Space (requirement: Spatial interaction gradient); verified by `testAWindowIsHereWhenOneOfItsSpacesIsShown`
- [x] 1.2 The window server names the Space of a window on the screen (requirement: Spatial interaction gradient); verified by `testTheMacNamesTheSpaceOfAWindowThatIsOnTheScreen`
- [x] 1.3 Each display shows a Space of its own (requirement: Spatial interaction gradient); verified by `testEachDisplayShowsASpaceOfItsOwn`
- [x] 1.4 The clipboard is back before the file is confirmed (requirement: Upload file via file dialog); verified by `testTheClipboardIsBackBeforeTheFileIsConfirmedAndIsNotWrittenTwice`
- [x] 1.5 A script that is stopped with the path in the clipboard (requirement: Upload file via file dialog); verified by `testAScriptThatIsStoppedWithThePathInTheClipboardIsSaid`
- [x] 1.6 back, forward and reload stop at a dialog (requirement: Native command warnings); verified by `testBackForwardAndReloadDoNotLeaveAPageUnderADialog`
- [x] 1.7 A page in front is not called one in the background (requirement: What the person is looking at stays); verified by `testAPageThatIsInFrontIsNotCalledOneInTheBackground`
- [x] 1.8 The confirm button and the Return (requirement: Upload file via file dialog); verified by `testFragmentUsesNamedConfirmationWithoutReturnFallback`
- [x] 1.9 A page with a global named `performance` (requirement: Navigation away from a PDF is read back); verified by `testAnyOtherDocumentEndsTheWaitQuietly`
