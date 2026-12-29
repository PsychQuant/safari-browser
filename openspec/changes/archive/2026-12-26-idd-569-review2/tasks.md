## 1. The changes

- [x] 1.1 Code that threw is an error for a value that is read in parts (requirement: A slot of the call's own that is gone before its length is read); verified by `testASlotThatIsThereWithNothingStoredIsAnError`
- [x] 1.2 A text or a snapshot whose page throws is an error (requirement: An empty value is told from no answer); verified by `testWhatThePageThrowsWhenItIsReadIsTheError`
- [x] 1.3 What is printed for an empty value is compared as it is (requirement: An empty value is told from no answer); verified by `testAnEmptyValueIsToldFromNoAnswer`
- [x] 1.4 What a daemon cuts off a value (requirement: An empty value is told from no answer); verified by `testWhatADaemonCutsOff`
