## 1. The log

- [x] 1.1 An address in a result is shortened before the result is cut (requirement: Daemon log redaction); verified by `testAnAddressInAResultLosesWhatCanBeACredential` and `testTheAddressIsShortenedBeforeTheResultIsCut`, which failed before the change
- [x] 1.2 So is one in the target of an `exec` request; verified by `testAnAddressInTheTargetOfAnExecRequestIsShortened`
- [x] 1.3 The line that the daemon writes for a request has no query, and the caller gets the whole address; verified by `testTheLineThatTheDaemonWritesHasNoQuery`
