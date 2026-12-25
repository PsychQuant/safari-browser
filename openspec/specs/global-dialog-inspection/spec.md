# global-dialog-inspection Specification

## Purpose

TBD - created by archiving change 'bounded-dialog-scan'. Update Purpose after archive.

## Requirements

### Requirement: Shared bounded worker
Global dialog reads SHALL wait at most 800 ms for inspection and SHALL share one in-flight AX worker allowance with the existing 95 ms entry probes. A busy allowance SHALL return unknown without queueing. The one exception is the look at all windows after a timeout, of the requirement "A dialog in another window after a timeout" in `blocking-dialog-probe`: it waits for the allowance within its 800 ms, and it reads a window that it could not read whole a second time. Late results SHALL remain isolated from subsequent calls.

No executable check: the exception added here points at the other requirement, whose examples test the wait and the second reading.

#### Scenario: A provider remains blocked
- **WHEN** an AX read exceeds the global deadline and a second global or entry probe arrives
- **THEN** the first caller returns incomplete within its waiting budget and the second returns unknown without creating another worker.

---
### Requirement: Complete global scanner
A global answer of none or one SHALL require complete window enumeration, valid unique window IDs, complete native-tree traversal and complete candidate details. Read failures, deadlines, and depth/node/window truncation SHALL remain incomplete. WebArea subtrees SHALL be excluded from native dialog discovery and details. Multiple known candidates, including nested native dialog roots, SHALL remain ambiguous without combining their controls. Native dialog subroles on a window root SHALL be recognized, unless the window is a browser window: one of its direct children is a toolbar (role `AXToolbar`) or a tab bar (role `AXOpaqueProviderGroup` with subrole `AXOpaqueProviderList`), and nothing else makes it one (#333). A browser window SHALL be walked like any other window, so that a sheet or a dialog inside it is found. The role, the subrole and the list of children of a node SHALL be read once in a scan, in however many windows it is listed and a failed read included, so that the walk and the details go by what the window was judged by. Judging a window SHALL take at most half of the time that is left, so that a child that does not answer leaves time to find a sheet; a dialog window whose list of children, or one of whose children, needs longer than that to answer is therefore reported as incomplete, although it could have been read. A direct child of a listed window whose role is `AXToolbar` SHALL NOT itself be a dialog, whatever subrole it reports, also when that cannot be read, and whether or not the window reports one; what is below it SHALL be walked, unless the window itself stays a candidate, whose answer is then incomplete. When no direct child is found to be a toolbar or a tab bar and one of them, or the list of them, cannot be read, the window SHALL stay a candidate, the answer SHALL be incomplete, and nothing of a child that could not be read, or of a toolbar or a tab bar found later among the children that were not judged, SHALL be in the candidate. The answer SHALL be incomplete also when the children that were not judged are read afterwards. Repeated nodes and cycles SHALL remain incomplete without inventing additional candidates. The look at all windows after a timeout (`blocking-dialog-probe`) is an exception: it reads each window by itself, and some of them twice, so there both hold within one read of one window, and a node that two windows list makes the answer incomplete only when it is a dialog. In that look a window in which either of the two reads finds a toolbar or a tab bar is no candidate. Unsupported or absent optional text/title attributes SHALL remain absent rather than count as failed reads; unnamed buttons SHALL be omitted from both the title and element lists. Unknown text-area editability SHALL remain incomplete.

#### Scenario: Fifteen readable windows
- **WHEN** fifteen readable windows contain no native dialog
- **THEN** dialog list returns the existing no-dialog message within one second.

#### Scenario: A late window cannot be read
- **WHEN** fourteen windows are clear and the fifteenth fails to respond
- **THEN** dialog list exits nonzero with an incomplete-inspection diagnostic rather than reporting no dialog.

#### Scenario: A complete native dialog
- **WHEN** one complete native dialog is present and all other windows are fully inspected
- **THEN** dialog list returns its source heading, readable body and button titles within one second.

#### Scenario: A web page window that reports a dialog subrole
- **WHEN** a window reports subrole `AXDialog` or `AXSystemDialog` and one of its direct children is a toolbar or a tab bar
- **THEN** the window itself is not a dialog, and what is inside it is inspected

##### Example: its toolbar has buttons
- **GIVEN** a window with subrole `AXDialog`, a toolbar with the button "Reload", a tab bar, and nothing else
- **WHEN** the scanner runs
- **THEN** the answer is none, and it is complete

##### Example: with a sheet
- **GIVEN** the same window with a sheet that says "Save as" and has the button "Cancel"
- **WHEN** the scanner runs
- **THEN** the answer is one dialog, "Save as", with the button "Cancel" only

---
### Requirement: Strict command integration
Dismissal SHALL synchronously re-inspect using the complete scanner in the original scope before invoking its existing decision callback. Without an explicit stable window scope, it SHALL retain complete global scanning and uniqueness. Only a complete single candidate SHALL authorize a press. The initial observation's stable window ID SHALL be checked again before decision or press callbacks, including unscoped commands. The pressed element SHALL come from the same ordered button snapshot used to decide its index. Session state and remaining deadline SHALL be checked before AXPress. An abandoned background inspection SHALL never perform a press.

#### Scenario: The second global scan is incomplete
- **WHEN** a prior unscoped list succeeded but the unscoped dismissal scan cannot inspect another window
- **THEN** no decision or press callback is invoked and dismissal reports incomplete inspection

#### Scenario: The chosen snapshot remains valid
- **WHEN** the complete re-read matches the original window ID, expected message and ordered titles
- **THEN** the existing named-button rule selects the corresponding element from that same re-read, with existing uncertain-delivery errors preserved

#### Scenario: Identical content moves to another window
- **WHEN** the first scan finds window 42 and the second finds only window 99 with identical message and buttons
- **THEN** no decision or press callback is invoked

##### Example: the same words in window 99

- **GIVEN** a first scan that found "Source Body" in window 42
- **WHEN** the second scan finds "Source Body" with the same buttons in window 99
- **THEN** the press is refused and nothing is pressed
