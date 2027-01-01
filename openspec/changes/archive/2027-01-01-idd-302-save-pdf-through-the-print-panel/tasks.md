## 1. Saving through the panel

- [x] 1.1 `dialog save-pdf` goes through the steps and leaves the panel as it was when one fails (Saving a page that printed itself). Checked by `testThePageIsSavedAndNothingIsPrinted`, `testAStepThatDoesNotComeAboutLeavesThePanelAsItWas` and on a real Safari.
- [x] 1.2 The file is found by its name, checked and moved (The file that the panel saves). Checked by `testAFileIsTakenWhenItIsWhole`, `testWhatCannotBeTakenStaysAndIsNamed`, `testOfTwoFilesOfTheNameNoneIsRemoved` and `testTheFileIsFoundByItsNameWhereverItIs`.

## 2. What is shown

- [x] 2.1 `dialog list --printer` (The printer of the panel). Checked by `testTheListingHasThePrinterOnlyWhenItIsAskedFor`.
- [x] 2.2 A panel that saves over the one that prints (The panels that macOS draws for Safari). Checked by `testThePanelThatSavesIsReadAndNotTheOneBelowIt` and on a real Safari.
