## Why

The last reviews of #544, #547, #493, #187, #557, #545, #474, #455, #283, #569, #528, #541 and #546 left 55 small points, collected in #570: texts that say more or less than the program does, behaviour that was wrong before those changes, and versions that no test tells from the right one. #573 is one more: with `--profile` and a Safari that gives no id for its windows, `click` and other commands could act in another window of the profile and end with success.

## What Changes

- `find text ""` and `find label ""` are refused, and `find` fails when the page is silent at a later step.
- Another dialog that is open after a timeout is named, and the error about a dialog says that it can be a file dialog left open by an earlier run.
- `pdf` without `--allow-hid` says to run the same command again with it, and prints no command that leaves out the window.
- `click --mark-tab` says what is known when the click closed its tab.
- Secrets are taken out of the text of a dialog also when they have several spaces, `script show` writes the bytes of the file, and a refused step names the parameter.
- A `js` step in the daemon writes no note about the window that it does not look up, and its warnings come to the caller.
- A position that was found within a profile is not counted within it a second time.
- The specifications, `README.md`, `CLAUDE.md` and `CHANGELOG.md` say what the program does, and a test fails for each version that #570 names.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `background-tab-diagnostics`: an empty text is a success only when the page answered
- `blocking-dialog-probe`: another dialog after a timeout, a file dialog left open, a window with exactly as many elements as are read
- `build-and-install`: a quoted source line ends a warning
- `command-pacing`: examples for a script, its checks and a step with a secret
- `document-targeting`: the error for a tab that was named by its number and is gone
- `element-interaction`: what `click` with a marker says when the page is silent
- `find-elements`: an empty text, what the error quotes, and a page that is silent at a later step
- `guarded-dialog-expectations`: the error for a dialog in another window
- `js-execution`: a position found within a profile is not counted again, for every command that runs code
- `navigation`: what a page can do to the answer, and a tab in another Space
- `page-info`: which commands ask again, and what a daemon cuts off
- `pdf-export`: what is suggested without `--allow-hid`
- `persistent-daemon`: who could read the log, and links at its place
- `script-exec`: how the steps that look up a window are counted, and the known differences of a `js` step
- `script-library`: JSON inside of JSON, the bytes of a file, and a value in the words of a step
- `tab-ownership-marker`: a click that closes its tab, and the marker that stays with `--mark-tab-persist`
- `unit-tests`: what the limit of 200 characters is for, and Ctrl-C while the call stacks are read

## Impact

- Affected specs: background-tab-diagnostics, blocking-dialog-probe, build-and-install, command-pacing, document-targeting, element-interaction, find-elements, guarded-dialog-expectations, js-execution, navigation, page-info, pdf-export, persistent-daemon, script-exec, script-library, tab-ownership-marker, unit-tests
- Affected code:
  - Modified: CHANGELOG.md, CLAUDE.md, README.md, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Commands/FindCommand.swift, Sources/SafariBrowser/Commands/PdfCommand.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Commands/SnapshotCommand.swift, Sources/SafariBrowser/Commands/TargetOptions.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Scripts/NamedScript.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Sources/SafariBrowser/Utilities/BlockingDialogGate.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/PageAnswer.swift, Sources/SafariBrowser/Utilities/WindowSpaces.swift, Tests/SafariBrowserTests/BlockingDialogErrorTests.swift, Tests/SafariBrowserTests/BlockingDialogGateTests.swift, Tests/SafariBrowserTests/BoundedDialogProbeTests.swift, Tests/SafariBrowserTests/DaemonLogFileTests.swift, Tests/SafariBrowserTests/DaemonRequestPreflightTests.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift, Tests/SafariBrowserTests/ExecJSStepTests.swift, Tests/SafariBrowserTests/FileDialogConfirmationPolicyTests.swift, Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, Tests/SafariBrowserTests/ResultSlotGoneTests.swift, Tests/SafariBrowserTests/SilentPageTests.swift, Tests/SafariBrowserTests/WindowPinCommandTests.swift, Tests/SafariBrowserTests/WindowSpacesTests.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, Tests/unit-runner-test.py, scripts/release-test.sh, scripts/run-unit-tests.py, scripts/strict-build-test.sh
  - New: (none)
  - Removed: (none)
