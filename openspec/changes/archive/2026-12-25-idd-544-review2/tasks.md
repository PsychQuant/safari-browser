## 1. The changes

- [x] 1.1 Plain words in the suggested command, also for a selector with a line break (requirement: Upload command preserves 10 MB JS hard cap under targeting flags); verified by `testTheSuggestedCommandNamesTheFileAndNothingElse`
- [x] 1.2 The title of a marked tab that moved, for a script that the daemon runs (requirement: A request whose client is gone is cancelled); verified by `testTheMarkedTabThatMovedGetsItsTitleBackAfterTheClientLeft`
- [x] 1.3 A scenario for the file dialog with a profile (requirement: No tab in front); verified by `testTheFileDialogOfAProfileIsForAWindowOfThatProfile`
