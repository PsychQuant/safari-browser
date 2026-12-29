## 1. The changes

- [x] 1.1 The marked tab is told by what was left in its page (requirement: The marker stays with one tab); verified by `testTheMarkedTabIsToldByWhatWasLeftInIt`
- [x] 1.2 No title is sent to be compared or written (requirement: The marker stays with one tab); verified by `testATitleWithAccentsIsPutBackAsItWas`
- [x] 1.3 A tab without a URL flag is known by its number (requirement: The marker stays with one tab); verified by `testTheMarkerIsTakenOffWhenAnotherTabBecomesTheCurrentOne`
- [x] 1.4 A page that does not answer is asked once (requirement: Best-effort title-restore on race); verified by `testAPageThatDoesNotAnswerIsAskedOnce`
