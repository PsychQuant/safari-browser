## MODIFIED Requirements

### Requirement: Supervisor ownership survives controller death
The host SHALL launch its supervisor as a new process-group leader and the actual worker SHALL inherit that group. The supervisor SHALL execute no CLI work and SHALL observe a lifetime pipe whose sole write owner is the host. EOF on that lease SHALL terminate the supervisor's live group even when the actual worker is stopped or unresponsive. No helper or descendant SHALL inherit the lease write end. Host-originated group signals SHALL use only its locally spawned, still-live or unreaped supervisor reservation, never a PID supplied in a worker message. The last signal SHALL precede reaping; lost ownership SHALL stop further signaling and surface a cleanup failure.

#### Scenario: Controller dies while the actual worker is stopped
- **WHEN** the process holding the sole lifetime writer dies while the actual worker is SIGSTOPed
- **THEN** the supervisor SHALL observe EOF and terminate its group
- **AND** verification SHALL observe actual worker termination, not infer it merely from controller exit

#### Scenario: Host dies after retirement TERM
- **WHEN** the host sends group TERM and then dies before escalating to KILL while an actual worker or ordinary descendant has not terminated
- **THEN** the supervisor SHALL still observe its lifetime lease and terminate the owned group independently of that worker
- **AND** the supervisor's TERM disposition SHALL NOT be inherited as ignored TERM by the actual CLI

#### Scenario: Actual CLI completes during TERM grace
- **WHEN** a one-shot CLI handles TERM and completes its cleanup within the 150 ms grace period
- **THEN** the supervisor SHALL remain alive long enough to record the actual CLI status rather than shortening grace by terminating itself
- **AND** when 150 ms after the TERM only the supervisor is left of the group, the host SHALL give it until 1 second after the TERM to write that status down before the KILL (#559); a group with any other member left gets the KILL after the 150 ms

##### Example: the supervisor is alone

| Left of the group 150 ms after the TERM | The supervisor ends | How it ended |
| --- | --- | --- |
| the supervisor | with status 7, 0.4 s after the TERM | status 7 |
| the supervisor | not by itself | the KILL, 1 s after the TERM |
| the supervisor and a process that it started | not by itself | the KILL |
| a program that was not started as a supervisor | with status 7, 0.4 s after the TERM | the KILL |

#### Scenario: An explicitly started daemon detaches
- **WHEN** a public daemon start command deliberately creates its separate service group
- **THEN** request cleanup SHALL leave that explicitly created daemon unaffected while terminating ordinary owned descendants

#### Scenario: A stopped leader is still reserved
- **WHEN** waitid reports a stopped event for the owned leader
- **THEN** the host SHALL keep it classified as not exited and SHALL NOT reap based on that event

#### Scenario: Group membership changes after an initial kill
- **WHEN** a live member remains or joins while the terminated leader is still reserved
- **THEN** retirement SHALL continue signaling only that reserved group until it is quiescent or the cleanup deadline expires
- **AND** an unconfirmed cleanup SHALL retain the owner instead of authorizing a new pair
