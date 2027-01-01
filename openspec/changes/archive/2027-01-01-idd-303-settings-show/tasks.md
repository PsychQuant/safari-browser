## 1. Read the settings

- [x] 1.1 The download location is a folder, a panel each time, or unknown with the reason (Download location). Checked by `testTheDownloadLocationIsReadOrUnknown`.
- [x] 1.2 One site that is named is shown, and a value is explained only where it was measured (Settings of one site). Checked by `testTheSettingsOfOneSite`, `testWithoutAHostNoSiteIsRead`, `testWithoutTheDatabaseNothingIsStored`, `testTheSameHostInOtherCapitalsIsNotMixedIn`, `testOnlyAHostIsTaken` and `testNothingIsWritten`.
- [x] 1.3 Checked against the Safari of this Mac: the folder is the one to which a test download went, and a site with a stored value is shown.
