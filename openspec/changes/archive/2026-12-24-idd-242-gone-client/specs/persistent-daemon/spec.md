## ADDED Requirements

### Requirement: A request whose client is gone is cancelled

While a request runs, the daemon SHALL look at intervals of 200 milliseconds whether its client is still there. A client is gone when it closed the connection or its process ended. A client that only shut down its writing side is still there: it can read the reply. What the client sent after the request SHALL NOT be read for this and SHALL NOT change the answer.

When the client is gone, the daemon SHALL cancel the request, give up its connection and write no reply. A cancelled request starts nothing more: a script starts no further step, and a request that has not reached Safari yet does not reach it. What already runs in Safari SHALL NOT be interrupted, so its effect can still happen. The daemon SHALL go on serving other clients.

`daemon.status` and `daemon.shutdown` SHALL NOT be cancelled in this way: a shutdown that was asked for goes on without its client.

#### Scenario: The client of a running request is gone

- **WHEN** a client closes its connection, or its process ends, while its request runs
- **THEN** the daemon cancels that request and starts nothing more for it
- **AND** another client gets its answers as before

##### Example: a script of three steps

- **GIVEN** a script of three steps, the second with `onError: continue`, whose first step is still running
- **WHEN** the client closes its connection, and the first step ends later
- **THEN** the second and third step do not start, and the run ends as cancelled
- **AND** a new client gets the answer to `daemon.status`

##### Example: a client that only stops writing

- **GIVEN** the same script and a client that shuts down its writing side while the first step runs
- **WHEN** the first step ends after more than four intervals
- **THEN** all three steps run
