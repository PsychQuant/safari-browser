## 1. The changes

- [x] 1.1 get text without a selector fails when the page says nothing (requirement: An empty value is told from no answer); verified by `testAnEmptyValueIsToldFromNoAnswer`
- [x] 1.2 A snapshot fails when the page says nothing (requirement: An empty value is told from no answer); verified by `testASnapshotOfAPageThatSaysNothingIsAnError`
- [x] 1.3 A value is printed as it is, whatever it begins with (requirement: An empty value is told from no answer); verified by `testWhatAValueBeginsWithIsPrintedAsItIs`
- [x] 1.4 What the page throws when a value is read is the error (requirement: An empty value is told from no answer); verified by `testWhatThePageThrowsWhenItIsReadIsTheError`
- [x] 1.5 A value of a profile is asked about again in its own window (requirement: An empty value is told from no answer); verified by `testAValueOfAProfileIsAskedAboutAgainInItsOwnWindow`
- [x] 1.6 get count takes its mark away when it fails (requirement: A command that acts on the page fails when the page says nothing); verified by `testASelectorThatThePageRefusesIsAnError`
