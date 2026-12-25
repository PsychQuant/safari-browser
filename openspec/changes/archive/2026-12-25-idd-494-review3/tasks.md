## 1. The changes

- [x] 1.1 A chosen window ends only its own note (requirement: What the person is looking at stays); verified by `testWhatDoesNotLetACommandWithoutATargetGoOn`
- [x] 1.2 Each hint says to ask the person (requirement: What the person is looking at stays); verified by `testEveryHintThatChangesWhatIsShownSaysToAskThePerson`
- [x] 1.3 The new window is the one that is printed (requirement: What the person is looking at stays); verified by `testTheWindowThatIsPrintedIsTheNewOne`
- [x] 1.4 A window without an id (requirement: What the person is looking at stays); verified by `testAWindowWithoutAnIDIsSaid`
- [x] 1.5 A full screenshot changes the page (requirement: What the person is looking at stays); verified by `testAFullScreenshotWithoutATargetIsAChange`
- [x] 1.6 What a failed command answers (requirement: Return command output); verified by `testTheChannelSaysWhyACommandFailed`
- [x] 1.7 The warning above 5 MB (requirement: Upload into a file field inside a frame of the page); verified by `testTheAdviceAboutABigFileFitsTheFrame`
