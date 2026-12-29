## Why

The fifth review of the branch of #556 found that the time a stuck supervisor gets had no test of its upper end, that one more test still compared one measured time with a limit, and that the changelog promised the exit code to every call, although the persistent mode, which is the default, reports none.

## What Changes

- The example of a supervisor that is alone says what happens to one that is stuck: it gets the KILL 1 second after the TERM.
- The test of the supervisor has that case. The test of the limit of a call that is too large for the persistent worker asks for one good try of ten.
- The changelog says which calls have their exit code more often.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-persistent-worker`: the example of a supervisor that is alone has the case of one that is stuck

## Impact

- Affected specs: mcp-persistent-worker
- Affected code:
  - Modified: tests, comments, `CHANGELOG.md`
  - New: (none)
  - Removed: (none)
