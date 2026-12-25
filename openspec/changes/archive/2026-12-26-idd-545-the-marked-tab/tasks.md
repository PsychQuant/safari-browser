## 1. The changes

- [x] 1.1 The click goes to the tab that was marked, or nowhere (requirement: The click goes to the marked tab); verified by `testTheClickGoesToTheTabThatWasMarked`
- [x] 1.2 No other tab gets the title or the click (requirement: The marker stays with one tab); verified by `testNoOtherTabGetsTheTitle`
- [x] 1.3 With a profile alone the marker is taken off in the window of that profile (requirement: The marker stays with one tab); verified by `testWithAProfileAloneTheMarkerIsTakenOffInItsWindow`
- [x] 1.4 A window whose id cannot be read (requirement: Ephemeral marker default); verified by `testWithoutTheIdOfItsWindowTheTabIsTheOneInFront`
- [x] 1.5 The tab in front is settled before it is marked (requirement: Ephemeral marker default); verified by `testTheTabInFrontIsSettledBeforeItIsMarked`
- [x] 1.6 What an error about the tab in front says (requirement: No tab in front); verified by `testWithoutTheIdOfItsWindowTheTabIsTheOneInFront`
- [x] 1.7 A click that closes the only tab went well (requirement: Best-effort title-restore on race); verified by `testAClickThatClosesTheOnlyTabWentWell`
