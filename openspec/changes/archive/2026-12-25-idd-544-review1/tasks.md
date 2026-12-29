## 1. The changes

- [x] 1.1 The suggested command holds a `'` with a combining accent, and a name that begins with `-` (requirement: Upload command preserves 10 MB JS hard cap under targeting flags); verified by `testTheSuggestedCommandNamesTheFileAndNothingElse`
- [x] 1.2 Files of 5, 6 and 11 MB go through the command (requirement: Upload into a file field inside a frame of the page); verified by `testFilesOf5And6And11MB`
