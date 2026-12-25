## 1. The changes

- [x] 1.1 A plain window is read whole, and a dialog beside the page is found (requirement: Bounded complete probing); verified by `testAPlainWindowIsReadWholeAndADialogBesideThePageIsFound`
- [x] 1.2 The text of a dialog comes from its first five levels (requirement: Bounded complete probing); verified by `testTheTextOfADialogIsReadFromItsFirstFiveLevels`
- [x] 1.3 The requirement about the chrome no longer says that a normal window is not read whole (requirement: Window chrome exclusion); verified by `testLargeTabBarNoLongerExhaustsTheNodeBudget`
