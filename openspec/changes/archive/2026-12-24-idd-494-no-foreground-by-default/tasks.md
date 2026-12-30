## 1. Behaviour

- [x] 1.1 Measure on Safari which script brings it forward: only `activate` and `set index` do
- [x] 1.2 New tabs, new windows and tabs that are found stay behind; `--foreground` shows them
- [x] 1.3 `open` and `tab new` print the flags that name the tab
- [x] 1.4 A command without a target is stopped, or told, after a page was opened behind
- [x] 1.5 `upload` opens the file dialog only with `--native` or `--allow-hid`
- [x] 1.6 `close` closes a tab where it is

## 2. Checks

- [x] 2.1 A test compares every place in the source that can bring something forward with a list
- [x] 2.2 Each command says whether it changes a page, and has no default to forget
- [x] 2.3 The help of the flags says that an agent asks first

## 3. Documents

- [x] 3.1 README with a table for scripts that have to change, CLAUDE.md, the changelog, the path document
- [x] 3.2 The live tests ask for the front with `--foreground`
