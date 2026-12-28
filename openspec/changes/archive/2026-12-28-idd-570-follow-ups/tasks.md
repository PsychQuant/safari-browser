## 1. The program

- [x] 1.1 `find` refuses an empty text, quotes what it searched for, and fails when the page is silent at a later step (requirement: Element not found handling); verified by `testFindSaysWhatItLookedFor` and `testAPageThatSaysNothingAtAStepOfFindIsAnError`
- [x] 1.2 Another dialog after a timeout is named, and a file dialog that was left open (requirement: Native command warnings); verified by `testAnotherDialogAfterATimeoutIsNamed` and `testSaysThatItCanBeAFileDialogThatWasLeftOpen`
- [x] 1.3 `pdf` without `--allow-hid` suggests no command that leaves out the window (requirement: Export page as PDF); verified by `testNoCommandWithoutItsWindowIsSuggested`
- [x] 1.4 A click that closes its tab says what is known (requirement: The click goes to the marked tab); verified by `testAClickThatSafariAnswersWithNoSuchTabSaysWhatIsKnown`
- [x] 1.5 Secrets in JSON inside of JSON and in the words of a step (requirement: Secrets of a script); verified by `testASecretInsideOfJSONInsideOfJSONIsTakenOut` and `testAStepWithASecretDoesWhatItsCommandDoes`
- [x] 1.6 The bytes of a script are shown as they are (requirement: Saving, listing and showing scripts); verified by `testTheCommandsWriteToTheRightPlace`
- [x] 1.7 A `js` step writes no note about its window, and its warnings come to the caller (requirement: `js` step result semantics match the CLI); verified by `testNoStepOfJSSaysThatItsWindowIsLookedUpAtEachStep`, `testTheWarningAboutAnOldFlagOfAStepComesToTheCaller` and `testAStepWithAnIdThatWasReadForANumberStopsWhenTheCurrentTabIsNotKnown`
- [x] 1.8 The checks of a step count in the note about the window of the run (requirement: Shared target resolution); verified by `testExecSaysThatEachStepLooksForTheWindowItself`
- [x] 1.9 A page that stops answering while a large value is read (requirement: An empty value is told from no answer); verified by `testAPageThatStopsAnsweringWhileTheProgressIsAskedIsSaid`
- [x] 1.10 A position within a profile is not counted twice (requirement: Safari gives no id for the windows of a profile); verified by `testATabOfAWindowWithoutAnIdIsNotMarked` and `testTheLaterQuestionsGoToTheWindowThatWasFound`

## 2. Tests for what no test held

- [x] 2.1 As many elements as are looked at (requirement: Bounded complete probing); verified by `testAWindowWithAsManyElementsAsAreLookedAtIsReadWhole`
- [x] 2.2 A dialog beside a page window that calls itself one (requirement: A dialog in another window after a timeout); verified by `testADialogBesideAPageWindowThatCallsItselfOneIsNamed`
- [x] 2.3 `upload --native` and `pdf --allow-hid` run the script of the file dialog; verified by `testTheTwoCommandsRunTheScriptOfTheFileDialog`
- [x] 2.4 `daemon start` takes the access list off the log (requirement: Captured file log writers retain their owned append sink); verified by `DaemonLogFileTests`
- [x] 2.5 The pacing of a run, of a step and of its checks (requirement: Explicit environment policy); verified by `PacedScriptTests`
- [x] 2.6 A tab in another Space that is not the current one (requirement: Open URL in current tab); verified by `OpenNewTabWindowTests`
- [x] 2.7 `DIST_DIR=.BUILD/out` is refused; verified by `scripts/release-test.sh`
- [x] 2.8 Ctrl-C while the test runner looks at a run that hangs (requirement: A unit test run that says nothing is ended); verified by `Tests/unit-runner-test.py`

## 3. Texts that say what the program does

- [x] 3.1 Requirements: Background target hint after failure, The strict build lists every warning, Window number resolved to its id at command start, A command that acts on the page fails when the page says nothing, Caller-bound dialog expectation, Navigation away from a PDF is read back, Ephemeral marker default, A unit test run that says nothing is ended
- [x] 3.2 `README.md`, `CLAUDE.md` and `CHANGELOG.md`
