## 1. The changes

- [x] 1.1 A supervisor that is alone and stuck gets the KILL 1 s after the TERM (requirement: Supervisor ownership survives controller death); verified by `testASupervisorThatIsAloneMayFinish`
- [x] 1.2 A call that goes the second way keeps its limit, in one of ten tries (requirement: ); verified by `testLargeArgumentRouteRetainsInvocationDeadlineAfterRetirementDelay`
