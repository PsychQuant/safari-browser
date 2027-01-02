## 1. The checks during an upload

- [x] 1.1 Tests in Tests/SafariBrowserTests/UploadBufferIsolationTests.swift with a page that is replaced, one that is reloaded and one that changes its own address, seen failing first
- [x] 1.2 Sources/SafariBrowser/Commands/UploadCommand.swift answers the address when the buffer is gone, and compares no address at the last step (Upload file via file dialog)

## 2. The specs

- [x] 2.1 openspec/specs/file-upload/spec.md says what is checked when (Upload file via file dialog)
- [x] 2.2 openspec/specs/performance-upload is removed (Bounded file upload)
