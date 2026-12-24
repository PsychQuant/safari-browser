## Why

The fourth review of #494 found that the channel still put the path of the program into an error, that an old note stopped `open --replace-tab` when no window is open any more, that a requirement still promised old scripts no change, and that a test could not see one flag without its advice.

## What Changes

- The channel says in its own words how a command was stopped, after what the command had written.
- A note counts for nothing when Safari says that it has no window, or no tab in front.
- The requirement about old scripts names the exception.
- Each flag is looked up alone in the help.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `non-interference`: a note when no window is open; what counts as passively interfering
- `document-targeting`: the exception for a command that names no tab after `open`
- `reply-tool`: what the error of a command says that was stopped or did not start

## Impact

- Affected specs: non-interference, document-targeting, reply-tool
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/BackgroundTabs.swift, channel/channel.ts, channel/command-output.js, Tests/SafariBrowserTests/ForegroundTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
