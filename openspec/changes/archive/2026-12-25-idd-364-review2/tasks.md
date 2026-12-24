## 1. The changes

- [x] 1.1 A window is read again when its current tab was moved (requirement: A title does not decide the profile); verified by `testTheWindowIsReadAgainWhenTheCurrentTabWasMoved`
- [x] 1.2 A complete reading stays (requirement: A title does not decide the profile); verified by `testWhatWasReadStaysWhenTheWindowIsGone`
- [x] 1.3 Two windows names that differ in a capital letter (requirement: A title does not decide the profile); verified by `testTheWindowIsReadAgainWhenItsNameChangedMeanwhile`
- [x] 1.4 What one reading is (requirement: The window enumeration returns one structured record per window); verified by `testAWindowWithoutAnIDIsReadByPositionWithTheSameBatchedGuard`
