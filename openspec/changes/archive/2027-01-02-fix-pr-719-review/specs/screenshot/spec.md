## MODIFIED Requirements

### Requirement: Take full page screenshot

The system SHALL capture the full scrollable page content when `--full` flag is provided. This is achieved by using JavaScript to get the full page dimensions, resizing the window temporarily, capturing, then restoring.

Before the resize the page SHALL be brought to its top, and the command SHALL wait 300 ms for what the scroll sets off. It SHALL leave out the scroll and these 300 ms only when the page was at `scrollX` 0 and `scrollY` 0 when its size was read and all of this holds in the page at the time of the scroll, a closed list:

1. `scrollX` and `scrollY` are 0.
2. `document.readyState` is `complete`.
3. `document.fonts.status` is `loaded`.
4. `document.getAnimations()` is empty.
5. Each of `document.images` is `complete`.

When one of them cannot be read, it does not hold. The window SHALL be resized and restored also when the 300 ms are left out, with the 500 ms after the resize.

The list does not show what a script still does, for example content that is fetched after the load or an animation made with `requestAnimationFrame`. To capture such a page at a certain moment, `wait` is run first.

#### Scenario: Full page screenshot

- **WHEN** user runs `safari-browser screenshot --full /tmp/full.png`
- **THEN** a PNG capturing the entire scrollable page is saved to `/tmp/full.png`

#### Scenario: The wait after the scroll to the top

- **WHEN** `screenshot --full` brings the page to its top
- **THEN** it waits 300 ms before it resizes the window, unless the page was settled there already

##### Example: a settled page at the top

- **GIVEN** a page at 0, 0 that is complete, with its fonts loaded, one complete image and no animation
- **WHEN** the page is brought to its top
- **THEN** it is not scrolled

##### Example: any other page

- **GIVEN** that page with one change: `scrollX` 4, `scrollY` 4, `readyState` `interactive`, fonts that are loading, no `document.fonts`, a second image that is not complete, one animation, or no `document.getAnimations`
- **WHEN** the page is brought to its top
- **THEN** it is scrolled, and the command waits

##### Example: where the page was before

| Position when the size was read | The page at the time of the scroll | 300 ms |
| ------------------------------- | ---------------------------------- | ------ |
| 0, 0 | settled at the top | left out |
| 0, 4 or 4, 0 | settled at the top | waited |
| could not be read | settled at the top | waited |
| 0, 0 | not settled, or no answer | waited |
