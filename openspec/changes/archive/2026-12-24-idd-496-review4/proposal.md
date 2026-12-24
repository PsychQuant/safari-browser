## Why

The fourth review of #496 found that the correction of the third one went too far: when the tab of a clean-up had moved and its client was gone, the list of the windows for the error message was refused, and that refusal ended the clean-up instead of the search for the tab.

## What Changes

- A list that cannot be made for the error message no longer ends a clean-up. The tab is looked up once more, as before the third correction.
- The specification says that the lookup of a tab belongs to the removal of an upload when no script of the upload had answered.

## Impact

- Affected specs: persistent-daemon, file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/DaemonGoneClientTests.swift
