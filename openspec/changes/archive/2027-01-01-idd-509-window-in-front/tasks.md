## 1. The window that was in front

- [x] 1.1 The loop over the ids gets them first, so `open --new-window` works on a real Safari (What the person is looking at stays). Checked by `testALoopOverWhatSafariSaysGetsItFirst` and on a real Safari.
- [x] 1.2 A window that is closed meanwhile or minimized is not put back, and two new windows are not told apart (What the person is looking at stays). Checked by `testTheWindowThatIsPrintedIsTheNewOne`.
