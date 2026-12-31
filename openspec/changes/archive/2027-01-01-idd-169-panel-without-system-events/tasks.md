## 1. Reader

- [x] 1.1 "The window and its dialog are read without System Events" holds. Checked by `testWhatIsAnsweredToEachQuestion`, `testWhatCannotBeReadIsNoAnswer`, `testAPanelThatTakesNoTypingIsNotTheFirstWindow`, `testTheButtonIsTheOneWithAnExactNameThatCanBePressed`, `testTheButtonIsPressedOnceAndOnlyWhenItIsAllowed` and `testWithoutAButtonTheScriptStops`.
- [x] 1.2 "Upload command accepts full TargetOptions on all execution paths" holds with the window known by its id while the menu is open. Checked by `testEveryCheckStopsTheScriptByItself`.

- [x] 1.3 "Native upload waits only on proven pending selection" holds with a short time for a selection that is unclear, and an upload whose Safari stays behind says so. Checked by `testAnUnclearSelectionIsReadAgainForAShortTime` and `testSafariThatDoesNotComeToTheFrontIsNotWaitedForToTheEnd`.
- [x] 1.4 "Native upload proves the selected path before confirmation" holds for what was read at most two seconds before. Checked by `testWhatWasReadBeforeThePressIsNotOld`, `testALastLookThatWasNotAnsweredIsMadeAgain`, `testThePressAsksOnceMore` and `testWhatWasSeenBeforePasteIsNotOld`.

## 2. Whole

- [x] 2.1 The full test suite passes (3714 tests), and the time and the outcome were measured again on a real Safari: 5.3 s at the median against 6.2 s for the version with key presses, eight times each in turn with release builds, and all eleven cases as expected.
