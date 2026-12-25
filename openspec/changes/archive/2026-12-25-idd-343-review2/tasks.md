## 1. The changes

- [x] 1.1 Names with the words of an end in them, and a cancelled test (requirement: A unit test run that says nothing is ended); verified by `test_a_run_that_hangs_names_the_tests_that_did_not_end`
- [x] 1.2 An output that cannot be kept, or only in part (requirement: A unit test run that says nothing is ended); verified by `test_an_output_that_cannot_be_kept_is_said`
- [x] 1.3 The start of a last line is kept, also when the reader has gone (requirement: A unit test run that says nothing is ended); verified by `test_the_last_bytes_of_a_run_that_is_ended_are_kept, test_a_run_is_ended_when_its_reader_has_gone`
