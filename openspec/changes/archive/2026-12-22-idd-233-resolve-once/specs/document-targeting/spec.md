## ADDED Requirements

### Requirement: A tab resolved from a URL pattern is checked again when its content is read

When a command resolved a URL flag (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`) to a tab whose window id is known, each later read of that tab through the bridge's JavaScript entry point or its page-text read (`get text` without a selector) SHALL check first that the tab's URL still satisfies the pattern. For the first three flags the check is in the same AppleScript as the read; for `--url-regex` it is a script of its own just before it. The check and the read are separate Apple events, so a navigation that lands between them is not detected.

When the check fails, or the tab or its window is gone, the pattern SHALL be looked up once more, within the profile the tab was resolved in, and the read SHALL be made again only in a tab of the same window. Otherwise the command SHALL fail and SHALL NOT print the other page's content.

With `--first-match`, `get text`, `get html` and the element read of `save-image` SHALL apply the flag to that second lookup as well: when several tabs match by then, the first of them is taken; when it is in the same window and so is read, a second warning names it. `save-image --with-cookies` SHALL NOT apply the flag there, because its download runs in the page of the tab as well: with several other matches it fails as ambiguous.

#### Scenario: A resolved tab that navigates before get text reads it

- **WHEN** a URL flag matches one tab, and that tab navigates to a URL the pattern does not match after the resolution and before the read
- **THEN** `get text` fails with the target-changed error
- **AND** prints no text

##### Example: each URL flag

| Flag | Tab at resolution | Tab at the read | Result |
| ---- | ----------------- | --------------- | ------ |
| `--url w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-exact https://w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-endswith w1.example/2` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |
| `--url-regex w1\.example/2$` | `https://w1.example/2` | `https://elsewhere.example/` | target changed |

#### Scenario: The first match navigates away before the read

- **WHEN** `--url w1.example --first-match` was resolved to tab 1 of a window whose tabs 1, 2 and 3 match, and tab 1 navigates elsewhere before the read
- **THEN** the read is made in tab 2 of that window
- **AND** standard error names tab 2 in a second `--first-match` warning

##### Example: each command

| Command | First read goes to |
| ------- | ------------------ |
| `get text` | tab 2 |
| `get text "#sel"` | tab 2 |
| `get html "#sel"` | tab 2 |
| `save-image out --element svg` | tab 2 |
| `save-image out --element img --with-cookies` | no tab: ambiguous |

#### Scenario: A tab that navigates during upload --js

- **WHEN** the tab of `upload --js --url w1.example/2` navigates to a URL the pattern does not match while the file is being transferred, and no other tab matches
- **THEN** the command fails and puts nothing into the file input

##### Example: the tab leaves the pattern

- **GIVEN** the tab navigates right after the page side of the transfer was prepared
- **WHEN** the next step looks the pattern up
- **THEN** the command fails with the document-not-found error, and no script that sets the input's files is sent
