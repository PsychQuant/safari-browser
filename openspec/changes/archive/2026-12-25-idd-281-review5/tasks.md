## 1. The changes

- [x] 1.1 An interrupted run leaves no temporary file (requirement: Build via Makefile); verified by `TERM while the stamp is being written exits 143`
- [x] 1.2 A perl that fails stops the run (requirement: Build via Makefile); verified by `a perl that ends with 1 ends the run, and its command is not run`
- [x] 1.3 A run killed in either call of git (requirement: Build via Makefile); verified by `the run after one that was killed in git describe does not wait`
