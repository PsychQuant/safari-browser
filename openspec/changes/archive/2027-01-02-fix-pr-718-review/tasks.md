## 1. The description of the publication

- [x] 1.1 openspec/specs/save-pdf/spec.md and CLAUDE.md describe writeVerified (The file is published through the verified path)
- [x] 1.2 Tests in Tests/SafariBrowserTests/TabPDFReaderTests.swift look at the destination's folder before and after the rename, not at a folder that nothing uses any more
- [x] 1.3 openspec/specs/performance-pdf-files is removed (Verified PDF publication)

## 2. Code that nothing uses

- [x] 2.1 Sources/SafariBrowser/Utilities/SavePDFFailure.swift has no case for a staging folder, and the comments name writeVerified
