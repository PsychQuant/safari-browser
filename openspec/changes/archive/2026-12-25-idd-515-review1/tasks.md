## 1. The changes

- [x] 1.1 The click is for the same page as the look before it (requirement: No tab in front); verified by `testTheUploadDialogIsForThePageInFrontOnlyWithoutATarget`
- [x] 1.2 A window with an id, and the limit of 2 seconds (requirement: No tab in front); verified by `testAWindowWithAnIDAndWithoutATabIsAskedAboutWithinTwoSeconds`
- [x] 1.3 A target that is only a profile (requirement: No tab in front); verified by `testPdfAndTheUploadDialogDoNotLookInFrontForANamedTarget`
- [x] 1.4 The exception for a marked tab that is gone (requirement: Ephemeral marker default); verified by `testATabThatGoesAwayUnderItsMarkIsAskedAboutOnce`
