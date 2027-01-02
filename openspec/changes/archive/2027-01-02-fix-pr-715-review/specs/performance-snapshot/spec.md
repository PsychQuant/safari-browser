## REMOVED Requirements

### Requirement: Snapshot and page log rendering

**Reason**: It held the text of the issues: the old code, and work to do. It did not say what the program does.

**Migration**: `--tail` is in debug-tools, "The last messages of a page". How a large snapshot is read is in snapshot, "One representation per snapshot". The other changes do not alter what is printed, which snapshot ("One line for each element", "One broken character does not hide a page", "Improved element descriptions") and debug-tools ("A message of a page is told from the next one") already say.
