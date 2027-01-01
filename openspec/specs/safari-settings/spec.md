# safari-settings Specification

## Purpose

TBD - created by archiving change 'idd-303-settings-show'. Update Purpose after archive.

## Requirements

### Requirement: Download location

`settings show` SHALL say where Safari puts a download: in a folder, with its path, or where a panel asks each time. It SHALL read this from the preferences `com.apple.Safari.SandboxBroker` (macOS 27.4, #388) and SHALL NOT change them. When the folder has another name or place by now, it SHALL give the present one. When a key is missing, has another type, or gives no folder that is there, the answer SHALL be "unknown" with the reason, and nothing SHALL stand in for it. Without `--host` the command SHALL NOT open a file under `~/Library/Safari/`, and Safari SHALL NOT have to run.

#### Scenario: Where a download goes
- **WHEN** `settings show` runs
- **THEN** it says the folder, that Safari asks, or that it is unknown and why

##### Example: what is said

| `AlwaysPromptForDownloadFolder` | `DownloadLocation` | Said |
| ------------------------------- | ------------------ | ---- |
| `false` | a bookmark of a folder | the path of the folder |
| `true` | any, or none | "Safari asks each time, in a panel" |
| missing | a bookmark | "unknown (AlwaysPromptForDownloadFolder is not stored)" |
| the number 1, or the text `no` | any | "unknown (AlwaysPromptForDownloadFolder is not a Boolean)" |
| `false` | missing | "unknown (DownloadLocation is not stored as a bookmark)" |
| `false` | data that is no bookmark | "unknown (DownloadLocation has no path that can be read)" |
| `false` | a bookmark of a folder that got another name | its path now |
| `false` | a bookmark of a folder that was deleted | "unknown (the folder that was chosen is not there)" |

---
### Requirement: Settings of one site

With `--host`, `settings show` SHALL also show what Safari stores for that host in `~/Library/Safari/PerSitePreferences.db`, read from a copy in memory as the other commands for local data do. It SHALL write nothing to the database. It SHALL explain a value only when what it does was measured, SHALL show any other value as it is stored and say that its meaning is not known, and SHALL say for a setting without a value that nothing is stored under this name and the general setting of Safari applies. It SHALL look for the whole host in small letters, as Safari writes it. When the database does not exist, nothing is stored: the command SHALL say so on stderr and succeed. When it cannot be read, the command SHALL fail as the other commands for local data do, and print nothing to standard output. It SHALL NOT have a way to list the sites that have settings, because that list is a record of where the person has been.

#### Scenario: What is stored for a site
- **WHEN** `settings show --host` runs for a host
- **THEN** the settings that are known by name come first, whether stored or not, and any other stored setting of that host follows

##### Example: what is shown

- **GIVEN** `www.example.test` with `Downloads` 0, `PopUpWindow` 2, `Camera` 1 and a `PageZoom` 1.5 whose name has no `PerSitePreferences` in front, and `example.test` with `Downloads` 7
- **WHEN** `settings show --host WWW.example.test` runs
- **THEN** it shows `downloads: 0 (allow)`, `pop-up windows: 2 (meaning not known)` `Camera: 1 (meaning not known)` and `PageZoom: 1.5 (meaning not known)`, and for `location` that nothing is stored
- **AND** nothing of `example.test` or of another site is shown

##### Example: without a host

- **WHEN** `settings show` runs without `--host`
- **THEN** the database is not opened, and the output has the download location alone

##### Example: without the database

- **GIVEN** no `PerSitePreferences.db`
- **WHEN** `settings show --host example.test` runs
- **THEN** it shows the download location and nothing stored for each setting that is known by name, and exits with 0

##### Example: what is no host

| `--host` | Result |
| -------- | ------ |
| `localhost` | taken |
| `https://example.test`, `example.test/a`, `example.test:8080`, `me@example.test`, an empty text | refused, with what a host is |
