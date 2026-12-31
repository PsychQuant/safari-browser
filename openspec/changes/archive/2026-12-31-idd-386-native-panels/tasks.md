## 1. Panels

- [x] 1.1 The requirement "The panels that macOS draws for Safari" holds in the scanner and in the look of each command. Checked by `testAFileChooserIsReadWholeWithoutTheNamesInIt`, `testTheWarningOfACommandHasNoNamesOfFolders`, `testNoNamesAreShownWhenItIsNotKnownWhetherItIsAPanel`, `testAnotherDialogKeepsWhatIsBelowANodeThatDoesNotSayItsRole`, `testFindingTheSheetsTakesAQuarterOfTheTimeAtMost`, `testAPanelWithoutAKnownCancelButtonIsLeftToThePerson`, `testASheetIsReadBeforeThePageBelowIt`, `testThePageBehindAPanelThatIsReadWholeIsNotAsked`, `testAPanelThatIsAWindowOfItsOwnIsAPanelToo`, `testTheWarningLooksAtASheetBeforeThePage`, `testNoButtonOfAPanelButTheOneThatCancelsIsPressed` and `testTheListingOfAPanelSaysWhatIsNotShown`.
- [x] 1.2 "The button that cancels a dialog" holds for a panel that chooses or saves a file. Checked by `testTheCancelButtonOfAFilePanelIsKnownByItsIdentifier` and `testBothOptionsPressTheButtonThatCancelsAFileChooser`.

## 2. Close

- [x] 2.1 "A tab that stays open after close" holds. Checked by `testCloseFailsWhenSafariKeepsTheTab`, `testTheCloseScriptAsksWhetherTheTabIsGone`, `testWhatTheCloseScriptTakesForClosed` and `testATabThatMayStillCloseLeavesNoPositionBehind`.

## 3. Whole

- [x] 3.1 The full test suite passes, and the three panels and `close` were tried on a real Safari.
