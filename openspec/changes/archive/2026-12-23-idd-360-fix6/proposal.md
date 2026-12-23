## Why

The review of #360 found that `open` said nothing when the page is in the front window and that window is in another Space, although the specification asks for a note there too, and that no test looked at what `open` itself writes to standard error.

## What Changes

- `open` prints the note for the front window as well. A tab that is the current one already gets no script.
- The silence of layers 1 and 2 is for a front window that is not known to be in another Space.
- The scenarios of layers 3 and 4 are tested on what `open` prints.

## Impact

- Affected specs: navigation, non-interference, human-emulation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, README.md
