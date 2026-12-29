## MODIFIED Requirements

### Requirement: Retrieval requires an explicit selection

`pdf-cache get` SHALL act only on a selection the caller states. The selection forms are a closed list of three; no other input SHALL be treated as a selection, and none SHALL be inferred from similarity to these:

1. a tab-targeting flag: `--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--window` or `--window-id` (each with or without `--tab-in-window`), `--document`, or `--tab`;
2. `--key <prefix>`;
3. `--source webkit-pdfs` with `--file <name>` or `--file <folder>/<name>`.

When no selection is given, the command SHALL fail before reading the cache and before creating any file. When more than one selection form is given, the command SHALL fail with a usage error. `--first-match` alone is not a selection. `pdf-cache get` SHALL refuse `--profile` with a usage error: it reads the default profile's network cache only, a named profile keeps its own store that is not read, and matching a named profile's tab URL against the default store could copy the default profile's version of the same URL. `pdf-cache list` SHALL say, when it finds nothing, that it read the default profile's network cache. The command SHALL NOT choose the newest, the largest, or the only PDF on the caller's behalf.

#### Scenario: nothing selected

- **WHEN** `safari-browser pdf-cache get out.pdf` runs with no selection flag
- **THEN** the command fails naming the three selection forms
- **AND** `out.pdf` does not exist afterwards and the cache was not read

##### Example: what the error names

- **GIVEN** any cache
- **WHEN** `safari-browser pdf-cache get out.pdf` runs
- **THEN** the error contains `--key <prefix>`, `--file <folder>/<name>` and a tab flag, and no file was written

#### Scenario: a profile is refused

- **WHEN** `safari-browser pdf-cache get out.pdf --profile Work` runs, with or without a selection
- **THEN** the command fails with a usage error that says only the default profile's cache is read, before any read

The flag is the only way the command is told about a profile whose cache to read. A preferred profile (capability `preferred-profile`, #554) is not refused: the tab is then looked for in the windows of that profile only, and the cache is that of the default profile as before. A tab chosen with `--url`, `--window`, `--window-id`, `--tab` or `--document` can still belong to a named profile, and its URL is then looked up in the default profile's cache. The name of a window is the only sign of its profile, and it is no proof: a page title can look the same, and the default profile can have a name in front too. So when the name of the tab's window begins as a named profile's does, the command SHALL write one warning to stderr before it reads the cache, and SHALL refuse nothing for it. The warning SHALL say that only the default profile's cache is read, that a PDF found there can be another sign-in's copy, that finding none says nothing about this tab, and that `save-pdf` saves what the tab shows; it SHALL NOT print the name. The name SHALL be read in the same script as the address, so that it is the name of the window the address came from. When the name cannot be read, there SHALL be no warning and no error. A tab without an address SHALL count as one with an empty address, with and without the daemon; the name SHALL NOT be taken for it.

#### Scenario: two selection forms

- **WHEN** `safari-browser pdf-cache get out.pdf --url plaud --key 0123abcd` runs
- **THEN** the command fails with a usage error before any read

#### Scenario: only one PDF is cached

- **WHEN** the cache holds exactly one PDF and `pdf-cache get out.pdf` runs with no selection
- **THEN** the command still fails; it does not select that PDF

#### Scenario: the window of the tab looks like a named profile's

- **WHEN** `safari-browser pdf-cache get out.pdf --url example.org` runs and the name of the tab's window begins with a profile
- **THEN** one warning is on stderr, and the command goes on as without it

##### Example: a hit and a miss

- **GIVEN** a tab whose window looks like a named profile's
- **WHEN** its address has a cached PDF, and when it has none
- **THEN** both runs warn once; the first writes the file and the second fails with no match

##### Example: how the window is read

- **GIVEN** a window without a profile in its name, and a window named `Work — Tab 1` with two tabs
- **WHEN** the tab is chosen by address, by window number, by window id, by document number, or with `--first-match` among several
- **THEN** only a tab of the second window counts, its background tab included, also when the windows change places before the read; a name that cannot be read counts as none

##### Example: a tab without an address

- **GIVEN** a tab without an address in the window named `Work — Tab 1`
- **WHEN** it is read, also through a daemon, which hands on an answer without white space at its ends
- **THEN** the address is empty and the window counts as one with a profile
