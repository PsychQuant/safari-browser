## 1. The changes

- [x] 1.1 The program and not a library loaded before it (requirement: Version handshake refuses mismatched client); verified by `testALibraryThatIsLoadedFirstIsNotTheProgram`
- [x] 1.2 The warning names the binaries of one stamp (requirement: Version handshake refuses mismatched client); verified by `testTheRefusalNamesTheBinariesOfOneStamp`
- [x] 1.3 A variable that changes nothing (requirement: Version handshake refuses mismatched client); verified by `testTheRunningImageIsNamedUnlessTheStampIsOverridden`
- [x] 1.4 The dirty rule is about a side that does not name its binary (requirement: Version handshake treats dirty builds as always-mismatched); verified by `testTheBinaryDecidesWhenBothSidesNameIt`
