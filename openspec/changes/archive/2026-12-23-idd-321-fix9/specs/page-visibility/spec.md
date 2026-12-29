## MODIFIED Requirements

### Requirement: wait names a hidden page at its timeout

`wait --js` SHALL ask for the state at each poll. When it times out and the last state it could read was `hidden`, the error SHALL say that the page was hidden and why that matters. `wait --for-url` reads an address and no page, so it SHALL ask once, when it times out, in the tab it looked at last; so SHALL a `wait --js` that never got a state, as with a condition that does not parse. That question takes at most 2 seconds, by which the command can end later. `wait --for-url` prints no warning; the error says it. A wait that ends well SHALL NOT ask more than its polls do.

#### Scenario: wait times out on a hidden page

- **WHEN** the condition does not hold before the timeout and the page was hidden when it was last read
- **THEN** the timeout error says so

##### Example: the reason is in the error

- **GIVEN** a hidden page where `window.ready` stays false
- **WHEN** user runs `safari-browser wait --js "window.ready" --timeout 600`
- **THEN** the error begins with `Timeout after 600 ms` and says that the page was hidden when it was last read
- **AND** on a visible page the error does not mention it

##### Example: asked at the end

- **GIVEN** a hidden page whose address never matches, and a condition that does not parse (`window.ready;`)
- **WHEN** user runs `safari-browser wait --for-url never --timeout 600`, and `safari-browser wait --js "window.ready;" --timeout 600`
- **THEN** each asks for the state once, after its last poll, and its error says that the page was hidden when it was last read
- **AND** on a visible page, or when nothing is answered, the error does not mention it
