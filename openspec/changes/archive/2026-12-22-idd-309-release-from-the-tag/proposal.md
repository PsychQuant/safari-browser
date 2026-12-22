## Why

`scripts/release.sh` checked the tree once and then built in the live checkout for minutes. A commit, a branch switch or an edit by another session in that time could end up in a signed and notarized binary, the dependency versions were whatever that checkout had resolved, and the output recorded neither (#309).

## What Changes

- The release is compiled in a fresh clone of the tag, at a fixed place under `.build`.
- Dependencies are built at the versions of the checkout's `Package.resolved`, and no others.
- The output gains `PROVENANCE` and `Package.resolved`; a real run is compared with its rehearsal.
- Inherited git variables are dropped; an out-of-date signature guard is refused.

## Non-Goals

- Tracking `Package.resolved` in git: the requirement "Git repository initialized" says git ignores it, and changing that is the maintainer's decision.
- Taking the IDD tree lock: the build no longer depends on the live checkout.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `build-and-install`: one requirement added; the scenario about two builds in one tree no longer names the release build.

## Impact

- Affected specs: `build-and-install`
- Affected code:
  - Modified: `scripts/release.sh`, `scripts/release-test.sh`, `docs/release.md`, `CLAUDE.md`, `CHANGELOG.md`
  - New: (none)
  - Removed: (none)
