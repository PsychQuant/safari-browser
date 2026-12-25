## 1. The changes

- [x] 1.1 The strict build lists a warning in a macro with its places and counts it once (requirement: The strict build lists every warning); verified by `scripts/strict-build-test.sh`
- [x] 1.2 A second strict build waits, also when the script is replaced or .build is deleted (requirement: The strict build lists every warning); verified by `scripts/strict-build-test.sh`
- [x] 1.3 An output folder in .build is refused (requirement: A release is built from its tag alone); verified by `scripts/release-test.sh`
- [x] 1.4 find role with an empty value finds nothing (requirement: none; the requirement is that of the first change); verified by `testAValueOfFindIsComparedAsItIs`
- [x] 1.5 What get prints has no secret of the address, with a record and without (requirement: none; the requirement is that of the first change); verified by `testWhatGetPrintsNeverCarriesASecretOfTheAddress`
