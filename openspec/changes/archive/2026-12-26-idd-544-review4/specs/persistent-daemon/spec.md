## MODIFIED Requirements

### Requirement: A request whose client is gone is cancelled

While a request runs, the daemon SHALL look at intervals of 200 milliseconds whether its client is still there. A client is gone when it closed the connection or its process ended. A client that only shut down its writing side is still there: it can read the reply. What the client sent after the request SHALL NOT be read for this and SHALL NOT change the answer.

When the client is gone, the daemon SHALL cancel the request, give up its connection and write no reply. A cancelled request starts nothing more: a script starts no further step, and a request that has not reached Safari yet does not reach it. Requests take turns at Safari, and a client can leave while its request waits, so the daemon SHALL ask at the last moment, before each step of a script and before each AppleScript it runs, whether the request was cancelled and whether its client is still there; it SHALL NOT wait for the next look for that. One thing is owed to the page and not to the client, and SHALL run all the same: putting back what the request changed for itself, a closed list of four, the title that an ephemeral tab marker replaced, the page slot that held a result, the page slot in which `upload --js` collected a file, and the scroll position that `screenshot` changed. A command that sends its scripts to the daemon one by one SHALL say so in the request that puts something back (`cleanup: true` in the parameters of `applescript.execute`), and the daemon SHALL run that script also when its client is gone, whether it was gone before the daemon began with the request, while the request waited its turn or while it ran; a daemon from before this ignores the parameter. Only the literal `true`, and only for `applescript.execute`, SHALL have this meaning. A tab that was named by its address can have moved by the time of its clean-up. When nothing is at its old place, the removal of a slot that held a result SHALL look the tab up once more, as every script for such a tab does; that lookup belongs to it. The putting back of a title SHALL look for the page that was marked among the tabs of its window, in the way of the tab-ownership-marker specification ("The marker stays with one tab"), also when its old place shows another tab by then; those looks belong to it. Both are made by the program that sends the script: by the daemon for the steps it runs itself, and by the command for the scripts it sends one by one, so that nobody makes them once such a command has ended. The two others SHALL NOT look a moved tab up: the slot of an upload is removed at its last place (`file-upload` has the rule and its two exceptions), and the scroll position is put back at the place where it was changed, and, when the id of the window could be read, only while the tab is still the current one there (`screenshot` has the rule). The list of the windows that an error message would hold does not, and SHALL NOT decide it: when that list cannot be made, also because the client is gone, the clean-up goes on. A daemon that ends SHALL NOT begin with such a request. What already runs in Safari SHALL NOT be interrupted, so its effect can still happen. The daemon SHALL go on serving other clients.

`daemon.status` and `daemon.shutdown` SHALL NOT be cancelled in this way: a shutdown that was asked for goes on without its client.

#### Scenario: The client of a running request is gone

- **WHEN** a client closes its connection, or its process ends, while its request runs
- **THEN** the daemon cancels that request and starts nothing more for it
- **AND** another client gets its answers as before

##### Example: a script of three steps

- **GIVEN** a script of three steps, the first with `onError: continue`, whose first step is still running
- **WHEN** the client closes its connection, and the first step fails later
- **THEN** the second and third step do not start, and the run ends as cancelled
- **AND** a new client gets the answer to `daemon.status`

##### Example: a client that only stops writing

- **GIVEN** the same script and a client that shuts down its writing side while the first step runs
- **WHEN** the first step ends after more than four intervals
- **THEN** all three steps run, and the client reads the reply

##### Example: a step that ends at once

- **GIVEN** the same script
- **WHEN** the client closes its connection and the first step ends in the same moment, before the next look
- **THEN** the second and third step do not start

#### Scenario: The client of a request that waits its turn is gone

- **WHEN** a request waits behind the script of another request and its client closes the connection
- **THEN** its script does not run when the turn comes, and the requests behind it are answered

##### Example: a script behind another

- **GIVEN** a first request whose script takes 1.5 seconds, a second whose script creates a file, and a third
- **WHEN** the client of the second closes its connection while the first script runs
- **THEN** the first and third get their replies, and the file was not created

#### Scenario: What is owed to the page still runs

- **WHEN** the client leaves while a script runs under a tab marker
- **THEN** the cleanup of an ephemeral marker runs as it does for a client that stayed (see "A title that is put back after the client left"), and a persistent one is not put on for a client that left before

##### Example: a marked title

- **GIVEN** a page titled `Title`, which does not change its title itself
- **WHEN** the client leaves during a run with the ephemeral marker, and leaves before a run with the persistent one
- **THEN** the title is `Title` after both, and it was marked during the first

##### Example: a slot with a result

- **GIVEN** a script whose result is kept in a slot of the page
- **WHEN** the client leaves as soon as the slot is there
- **THEN** the result is not read, and the slot is gone from the page

##### Example: a clean-up that a command sent by itself

- **GIVEN** a request with `cleanup: true` that waits behind a script of 1.5 seconds
- **WHEN** its client closes the connection while it waits
- **THEN** its script runs when its turn comes

##### Example: a clean-up that had not begun

- **GIVEN** a daemon that has read a request and is held up before it begins with it
- **WHEN** the client closes its connection, the daemon has seen that, and goes on
- **THEN** the script runs when the request says `cleanup: true`, and does not run when it says `false`, `1`, `"true"` or nothing

##### Example: a daemon that ends

- **GIVEN** the same request with `cleanup: true`
- **WHEN** the daemon ends before it goes on
- **THEN** the script does not run

#### Scenario: A clean-up whose tab moved

- **WHEN** a step that the daemon runs removes its result slot in a tab that was named by its address, the client is gone, and the tab moved so that nothing is at its old place
- **THEN** the tab is looked up once more by its address, and the clean-up runs there

##### Example: the tab is found by its address

- **GIVEN** a slot in tab 2 of window 7, named by `named.example`; tab 1 was closed, so the tab is tab 1 now, and Safari answers -1719 or -1728 for tab 2
- **WHEN** the slot is removed for a client that is gone
- **THEN** the removal runs in tab 1

#### Scenario: The lifecycle methods go on without their client

- **WHEN** the client of `daemon.shutdown` closes its connection before the daemon has begun with it
- **THEN** the daemon shuts down

##### Example: a shutdown

- **GIVEN** a `daemon.shutdown` request that is held up for longer than four looks
- **WHEN** its client has closed the connection
- **THEN** the socket is gone after the request goes on

#### Scenario: A title that is put back after the client left

- **WHEN** the client leaves while the daemon runs a script with `--mark-tab`
- **THEN** the cleanup of the marker runs as it does for a client that stayed: the tab-ownership-marker specification says when it puts the title back ("The marker stays with one tab", "Best-effort title-restore on race"), and no other title is touched

##### Example: the marked tab moved

- **GIVEN** tabs with `x.example`, `a.example/1` and `a.example/2`, and `exec --url a.example --first-match --mark-tab` with the step `click a`, which marks the second
- **WHEN** the first tab closes and the client leaves during the click
- **THEN** the title of `a.example/1` is put back, although the place where it was shows `a.example/2`, and that title stays as it is
