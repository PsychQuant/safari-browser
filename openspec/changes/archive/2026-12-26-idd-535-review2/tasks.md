## 1. The changes

- [x] 1.1 Half a line in front of a start or an end (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_hangs_names_the_tests_that_did_not_end`
- [x] 1.2 Why a call stack is missing (requirement: A unit test run that says nothing is ended); verified by `test_a_run_is_ended_without_the_call_stacks`
- [x] 1.3 No more call stacks than eight (requirement: A unit test run that says nothing is ended); verified by `test_no_more_call_stacks_are_read_than_that`
- [x] 1.4 A look that cannot start (requirement: A unit test run that says nothing is ended); verified by `test_what_cannot_be_looked_at_is_said_and_the_run_is_ended`
- [x] 1.5 Ctrl-C (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_is_interrupted_meanwhile_leaves_nothing`
- [x] 1.6 Processes that nobody could list (requirement: A unit test run that says nothing is ended); verified by `test_processes_that_nobody_could_list_are_said`
