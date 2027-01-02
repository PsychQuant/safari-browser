## REMOVED Requirements

### Requirement: Daemon request handling and logs

**Reason**: It held the text of #688, #689, #690, #698, #706 and #708, which describes the code before the change and lists work to do. Except for `daemon logs --tail N` and a result that is not JSON, the change leaves what the commands do as it was.

**Migration**: Both are in persistent-daemon, "Daemon subcommand group for lifecycle management" and "Daemon log redaction".
