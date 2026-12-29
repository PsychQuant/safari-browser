## 1. Texts of a page in errors

- [ ] 1.1 The requirement "The text of a page in an error does not act on the terminal" holds: `TerminalText.visible` escapes the control characters and nothing else, and what the page threw goes through it where it enters the message of `js`, of the commands that act on or read the page, of the commands with a marker, of `upload --js` and of `save-image --with-cookies`. Checked by the tests in `PageTextInErrorsTests`, which fail without it.
- [ ] 1.2 The texts of an element and the address of a resource go through it in the errors of `screenshot --element` and `save-image`. Checked by `testTheTextsOfAnElementAreShownWithoutControlCharacters`.
- [ ] 1.3 An ordinary message, the hint about `eval()` and what goes to stdout are as before. Checked by `testAnOrdinaryMessageIsWhatItWas` and the full test suite.
- [ ] 1.4 The requirement "Secrets of a script" holds: `ScriptSecrets` knows each form of a secret with escapes in the place of control characters as well. Checked by `testASecretIsFoundWhereItsControlCharactersAreEscaped`, which fails without it.
