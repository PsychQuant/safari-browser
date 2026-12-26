## 1. The changes

- [x] 1.1 The time counts from before the first question to Safari (requirement: Reading commands say that a page is hidden); verified by `testTheScriptsOfTheCommandsCompareTheAddress`
- [x] 1.2 The question by itself (requirement: Reading commands say that a page is hidden); verified by `testTheQuestionByItselfGivesTheStateAndTheAddress`
- [x] 1.3 The address is asked for only when it is compared (requirement: Reading commands say that a page is hidden); verified by `testAWaitThatHasNoStateAsksForItAtItsTimeout`
- [x] 1.4 A run that is ended for silence says which processes it had, and where their call stacks are (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_hangs_leaves_what_it_was_doing`
- [x] 1.5 The run is ended as before when that cannot be read (requirement: A unit test run that says nothing is ended); verified by `test_a_run_is_ended_without_the_call_stacks`
- [x] 1.6 What an issue or a comment says starts and ends no test (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_hangs_names_the_tests_that_did_not_end`
- [x] 1.7 A run that closed its output is ended when its reader has gone (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_closed_its_output_is_ended_when_its_reader_has_gone`
- [x] 1.8 What was read before the reader went is kept (requirement: A unit test run that says nothing is ended); verified by `test_what_was_read_before_the_reader_went_is_kept`
- [x] 1.9 A window before the last one that closes fails the listing (requirement: A title does not decide the profile); verified by `testAWindowBeforeTheLastOneThatClosesFailsTheListing`
- [x] 1.10 The order of the reads of a window (requirement: The window enumeration returns one structured record per window); verified by `testATitleThatNeverStandsStillIsReadThreeTimes`
- [x] 1.11 The test of a busy worker looks at both calls; verified by `testEveryBlockingProviderPhaseHasABoundedCallerWaitAndNoQueue`
- [x] 1.12 A pin whose query was cut off by the cancellation; verified by `testACancelledPinThrowsInsteadOfFallingBack`
- [x] 1.13 The limit of `mcp` through the command itself; verified by `testTheLimitOfTheCommandEndsACall`
- [x] 1.14 The windows are listed after the removal; verified by `testTheRemovalGoesToTheLastPlaceAndOnlyItIsOwed`
- [x] 1.15 A library that is loaded first does not stop the calls of `mcp`; verified by `testALibraryThatIsLoadedFirstDoesNotStopTheCalls`
- [x] 1.16 An older CLI can read the handshake; verified by `testEncodingIsCompatibleWithLegacyVersionDecoder`
- [x] 1.17 The four files are named; verified by `testEveryAddressThatIsPutIntoTextGoesThroughTheRedaction`
