## Why

The profile of a window was everything before the first ` — ` of its name (#364). In the default profile the name is the page title, so a page could put its window into another profile, and `--profile` acted on it. `--profile` is how a person on a shared machine keeps away from the windows of others.

## What Changes

- The profile is what the window name has in front of the title of the current tab, which the same listing reads.
- When the two do not fit, a title with ` — ` in it gives no profile.

## Impact

- Affected specs: window-enumeration, document-listing
- Affected code: Sources/SafariBrowser/UrlMatcher.swift, Sources/SafariBrowser/WindowEnumerationDecoder.swift
