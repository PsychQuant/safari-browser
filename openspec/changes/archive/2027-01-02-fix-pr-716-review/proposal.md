## Why

Every tenth chunk of `upload --js` answers the address of the page. When another page took the place of the first one, the buffer was gone and the chunk answered `GONE` instead, which the error then showed as the new address. A comparison of the address at the last step made an upload of fewer than ten chunks fail on a page that only changed its own address. The capability `performance-upload` held the text of the issues (#681, #682, #683), not what the command does.

## What Changes

- The tenth chunk answers the address also when the buffer is gone. The error names the old and the new address, or, when they are the same, says that the data is not in the page.
- The address is not compared at the last step. The buffer alone says whether it is still the same page.
- `file-upload` says what is checked when, and `performance-upload` is removed.

## Impact

- Affected specs: file-upload, performance-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadBufferIsolationTests.swift
