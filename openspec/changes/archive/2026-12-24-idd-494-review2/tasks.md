## 1. The program

- [x] 1.1 The error of a step that names no tab keeps its text in the daemon (requirement: What the person is looking at stays); verified by `testTheStepsOfExecAreStoppedOneByOne`
- [x] 1.2 Notes that are written together are all kept, and one that cannot be written is said; verified by `testNotesOfCommandsThatEndTogetherAreAllKept` and `testANoteThatCannotBeWrittenIsSaid`
- [x] 1.3 A hint that names the flag says to ask the person; verified by `testAHintThatNamesTheFlagSaysToAskThePerson`

## 2. The specification and its tests

- [x] 2.1 The place that is printed is that of the new tab; verified by `testThePlaceThatIsPrintedIsThatOfTheNewTab`
- [x] 2.2 The result of the channel tool holds stderr (requirement: Return command output); verified by `testTheChannelGivesWhatTheCommandSaid`
- [x] 2.3 `upload` and `close` as they are now (requirements: Backward compatibility with existing scripts, Target a window by its stable id, Window number resolved to its id at command start, The enumeration decoder fails closed, Upload file via file dialog); verified by the tests marked with the new examples
- [x] 2.4 The daemon brings nothing forward (requirement: Daemon mode does not lower the default non-interference guarantees); verified by `testStepsInTheDaemonOnTheTabInFrontBringNothingForward`
- [x] 2.5 The marked tests run the commands of their scenarios; verified by seven parts of the program taken out one at a time, each seen by a test
