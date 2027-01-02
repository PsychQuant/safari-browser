## Why

`find ... fill` looks for the element and fills it in one step now (#678). When the tab runs no code, the command cannot know that nothing was done, and its error says so. The requirement still says that nothing was done in the page.

## What Changes

- The scenario "The page does not answer the search" tells `fill` apart from the other actions.

## Impact

- Affected specs: find-elements
- Affected code: none
