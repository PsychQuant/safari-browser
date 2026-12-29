## 1. The changes

- [x] 1.1 The environment is handed on as it is (requirement: A script reaches Safari with its characters as they are); verified by `testTheEnvironmentIsHandedOnByteForByte`
- [x] 1.2 A stream that is closed is the null device (requirement: A script reaches Safari with its characters as they are); verified by `testAChildIsStartedAsFoundationStartsIt`
- [x] 1.3 A NUL is an error (requirement: A script reaches Safari with its characters as they are); verified by `testANULInWhatAProgramIsGivenIsAnError`
- [x] 1.4 An address ends where it ends also inside of a secret (requirement: Secrets of a script); verified by `testAnAddressEndsWhereItEndsAlsoInsideOfASecret`
- [x] 1.5 The folder of the scripts inside of a link that leads nowhere (requirement: none; the mark of the test); verified by `testTheListFollowsALinkAndSaysWhenAFolderCannotBeRead`
- [x] 1.6 A program that ends without reading what it is given (requirement: none; the program was right); verified by `testAScriptWithASecretReachesOsascriptOnItsStandardInput`
