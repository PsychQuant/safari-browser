## 1. Scripts on standard input

- [x] 1.1 No script of a command is an argument (No script in the arguments of a process; Output shows the URL without its secrets; A script reaches Safari with its characters as they are). Checked by `testNoScriptIsAnArgumentOfItsProcess`, `testWhatAScriptSaysIsTheSame`, `testNoOtherPlaceGivesAScriptAsAnArgument` and on a real Safari.
- [x] 1.2 The worker of an upload reads its request from standard input. Checked by `testTheErrorOfTheWorkerKeepsItsNumber`, `testTheRequestIsReadFromAPipe` and on a real Safari.
