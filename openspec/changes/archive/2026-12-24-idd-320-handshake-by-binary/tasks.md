## 1. The handshake

- [x] 1.1 The binary decides when both sides name it, the stamp when one does not (requirement: Version handshake refuses mismatched client); verified by `testTheBinaryDecidesWhenBothSidesNameIt`
- [x] 1.2 The field is added and checked, and a handshake without it stays valid; verified by `testTheHandshakeCarriesTheImageAndStaysReadable` and by a CLI from before the change that queried and stopped a new daemon
- [x] 1.3 An override of the stamp, and an image that cannot be read, leave the field out; verified by `testTheRunningImageIsNamedUnlessTheStampIsOverridden`
- [x] 1.4 The messages name the binary when the stamps are the same, and tell a dirty build to restart the daemon; verified by `testTheNotesNameTheBinaryAndDoNotCallADirtyBuildHopeless`
