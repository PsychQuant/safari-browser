## 1. The changes

- [x] 1.1 The tests of Swift Testing that hang come from the events (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_hangs_names_the_tests_that_did_not_end`
- [x] 1.2 The file with the events, and nothing of it left behind (requirement: A unit test run that says nothing is ended); verified by `test_the_tests_are_told_where_to_write_their_events`
- [x] 1.3 No room for the events (requirement: A unit test run that says nothing is ended); verified by `test_the_tests_run_without_their_events_when_there_is_no_room`
- [x] 1.4 A long command is cut off with a sign (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_hangs_leaves_what_it_was_doing`
- [x] 1.5 Ctrl-C leaves the output and the names of the tests (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_is_interrupted_meanwhile_leaves_nothing`
- [x] 1.6 The look takes 60 seconds at most (requirement: A unit test run that says nothing is ended); verified by `test_no_more_call_stacks_are_read_than_that`
