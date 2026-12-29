## 1. The changes

- [x] 1.1 A tab that gives no answer to the mark is not marked (requirement: The click goes to the marked tab); verified by `testATabThatIsStillLoadingIsNotMarked`
- [x] 1.2 Without an id, the address is looked at and no tab of another profile is named (requirement: The click goes to the marked tab); verified by `testAWindowWithoutAnIdIsNotCountedWithinTheProfileTwice`
- [x] 1.3 A page that was loaded anew, in both modes (requirement: The click goes to the marked tab); verified by `testTheClickGoesToTheTabThatWasMarked`
- [x] 1.4 The results of the steps when a click closed the tab (requirement: Best-effort title-restore on race); verified by `testAClickThatClosesTheOnlyTabWentWell`
- [x] 1.5 The error names the window of the profile (requirement: A tab that changed under a profile); verified by `testTheErrorOfATabThatChangedNamesTheWindowOfTheProfile`
