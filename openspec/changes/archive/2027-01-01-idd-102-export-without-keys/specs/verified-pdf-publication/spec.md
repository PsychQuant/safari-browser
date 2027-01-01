## MODIFIED Requirements

### Requirement: Single deadline native script
The exporter and snapshot observation SHALL share a monotonic 60-second default budget. The watchdog of the script SHALL use what is left of it, and so SHALL the wait for the file that the panel saves. Cancellation or expiration SHALL prevent starting publication. An uncertain publication SHALL NOT be retried.

One script SHALL check the target and bring it forward (pdf-export). "Save" SHALL be pressed once, after the address was compared. Errors SHALL say when a panel may still be open.

#### Scenario: Timeout before output is ready
- **WHEN** the shared deadline expires before a complete snapshot can be published
- **THEN** no destination publication begins and the command fails explicitly
