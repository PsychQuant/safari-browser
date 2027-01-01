## 1. Which tab closed

- [x] 1.1 The address of the tab decides (A tab that stays open after close). Checked by `testWhatTheCloseScriptTakesForClosed`, `testOneOfTwoTabsWithTheSameAddressIsClosed`, `testAWindowWithoutAnIDIsNotAskedAbout`, `testAnAddressThatCannotBeReadDoesNotStopTheClose`.
- [x] 1.2 An answer that proves nothing is no success. Checked by `testMalformedOrForeignReplyCannotConfirmClosure`, `testNoUnverifiedReplyBecomesSuccessOrASecondClose`, `testLostCloseResponsesRemainUnconfirmed`.
- [x] 1.3 Only the notes of the window are lost. Checked by `testAChangedListCanInvalidateAnEarlierNoteOnlyInThatWindow`.
