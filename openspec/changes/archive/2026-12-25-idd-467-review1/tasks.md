## 1. The changes

- [x] 1.1 `get count` leaves its mark also when the read throws (requirement: Reading commands say that a page is hidden); verified by `testOnlyThePageThatWasReadAnswersBehindANumber`
- [x] 1.2 The whole scripts compare the address (requirement: Reading commands say that a page is hidden); verified by `testTheScriptsOfTheCommandsCompareTheAddress`
- [x] 1.3 A tab without an address at the end of a wait (requirement: wait names a hidden page at its timeout); verified by `testAWaitTakesNoStateFromAPageWithAnotherAddress`
- [x] 1.4 No window is asked after 5 seconds (requirement: documents gives the visibility of each tab); verified by `testNoWindowIsAskedFromFiveSecondsOnOrAfterTheClockWasPutBack`
- [x] 1.5 A tab that was listed without an address is unknown (requirement: documents gives the visibility of each tab); verified by `testDocumentsAskTheCurrentTabsInOneScript`
