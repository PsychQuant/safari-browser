## 1. The changes

- [x] 1.1 The message of a failed request loses the query of an address (requirement: Daemon log redaction); verified by `testTheMessageOfAFailedRequestLosesTheQuery`
- [x] 1.2 A single quote behind `data:` does not make it text (requirement: Daemon log redaction); verified by `testAnAddressInAResultLosesWhatCanBeACredential`
