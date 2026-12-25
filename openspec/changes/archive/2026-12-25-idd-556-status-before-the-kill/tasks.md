## 1. The changes

- [x] 1.1 A supervisor that is alone 0.15 s after the TERM may finish, up to 1 s; anything else gets the KILL (requirement: Supervisor ownership survives controller death); verified by `testASupervisorThatIsAloneMayFinish`
- [x] 1.2 The status of a worker that ended in time gets through with the KILL of the program (requirement: Supervisor ownership survives controller death); verified by `testTheStatusOfAWorkerThatEndedInTimeGetsThrough`
- [x] 1.3 A caller of a slow read of the windows is back before the read, in one of ten tries; verified by `testWorkerContentionAndSlowIdentityReadsAreBounded`
