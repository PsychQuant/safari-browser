#!/bin/bash
# Build, sign and (optionally) notarize the release binary (#280).
#
# usage: DEVELOPER_ID=<cert sha-1> [NOTARIZE=1] scripts/release.sh   (from the repo root)
#        EXPECTED_TEAM_ID=<team> comes from the environment or from .env there (see below)
#
# Output is dist/<tag>/ : the signed binary, its sha256 (the hash alone, one line),
# PROVENANCE and Package.resolved (what it was built from) and NOTARIZATION.json
# (notarytool's JSON answer). Without NOTARIZE=1 nothing is submitted
# for notarization and the output is dist/<tag>-DRYRUN/ with a DRYRUN-NOT-NOTARIZED
# marker, so a rehearsal never takes the release's directory and does not block it. Its
# binary is still a valid Developer ID binary; the directory name and the marker are
# what tell it apart, so do not upload it. (A rehearsal also signs with `--timestamp`,
# which sends the signature's hash to Apple's timestamp server; RELEASE_TIMESTAMP=none
# leaves that out. Whether macOS checks certificates online while signing or on the
# binary's first run has not been measured either way.)
#
# This script never creates or pushes a tag and never calls gh. Publishing is the
# maintainer's act; the commands are printed at the end. scripts/release-test.sh checks
# every run for a gh call and for any git call outside a short read-only list.
#
# Why the checks are shaped the way they are:
#   - Every check that does not need the build product runs before the build. A
#     Universal build is minutes and a notarization is more, so a missing identity, a
#     dirty tree or a dead notary profile must cost seconds. (Through `make`, the
#     install-signature guard may be compiled first if it is out of date.)
#   - The identity must be the 40-hex SHA-1 of a valid Developer ID Application
#     certificate, matched on its own line of `security find-identity -v`. A substring
#     match let `0` or `valid` through with an empty keychain.
#   - "Clean tree" means: nothing untracked anywhere (`--untracked-files=all`, so
#     status.showUntrackedFiles cannot hide it) AND nothing untracked under Sources/ or
#     Package.swift even if git ignores it: SwiftPM compiles every .swift file in the
#     target, whatever git is told to show.
#   - HEAD must carry exactly ONE `v[0-9]*` tag (the same selector as stamp-version.sh,
#     so `idd-217-baseline` cannot stand in). With several, `git describe` picks one
#     (an annotated rc beats a lightweight final; v1.2.10 beats v1.2.9) and so does the
#     stamp, so the run would build and print publish commands for the wrong tag. The
#     tag must look like vX.Y.Z: the text becomes a directory name and is printed in
#     commands for the maintainer to run.
#   - The binary must report the tag itself. A stamp that did not take reports
#     `unknown`, and a release that cannot say what it is defeats #278. Info.plist holds
#     the version a second time (CFBundleVersion), written by hand, so it is compared (#672).
#   - What the binary is signed WITH is pinned (#310). The entitlements must be exactly
#     EXPECTED_ENTITLEMENTS_JSON below, in the file before the build and in each slice of
#     the signed binary after it: the install-signature guard only asks whether
#     apple-events is present, so a file that also named, say,
#     cs.allow-dyld-environment-variables passed every check. The team must be
#     EXPECTED_TEAM_ID, which is read from the environment or from one line of a
#     git-ignored .env and is never written into this repository: a second Developer ID
#     identity in the keychain has the same shape and a different designated
#     requirement. The signature must also carry the identifier of Info.plist (the
#     linker embeds it; without it codesign falls back to the file name). .env is
#     read, not sourced: it may hold other tools' settings, and none of it is run.
#   - ENTITLEMENTS, DIST_DIR and BINARY_NAME are private knobs: the tests use them and
#     `make release-signed` removes them from the environment. They are still checked,
#     because this script can be run directly and each of them becomes an argument of
#     mkdir, mktemp, cp, mv or codesign, none of which is given `--`.
#   - The build runs in a clone of the tag, never in the live checkout (#309): the build
#     takes minutes, and in the live one a commit, an edit or a branch switch by another
#     session went into it unnoticed. The clone has no ignored files, no local SwiftPM
#     settings and no old .build. Its place is fixed because the linked binary holds
#     the absolute paths of its object files, so another path can change the cdhash,
#     and the rehearsal's cdhash is meant to be comparable with the release's.
#   - Dependencies are the versions in this checkout's Package.resolved, and SwiftPM may
#     not resolve anything else. git ignores that file, so a tag alone does not fix the
#     versions; the file is put into the output, and PROVENANCE names its hash.
#   - `--timestamp` is what separates this from `make install-signed`: Apple refuses a
#     binary without a secure timestamp. `RELEASE_TIMESTAMP=none` exists for offline
#     rehearsals only and is refused together with NOTARIZE=1.
#   - Only the status `Accepted` passes. notarytool's exit code is not trusted to mean
#     "accepted" (an Invalid verdict is a completed submission), and a zero exit with an
#     unreadable answer is not trusted either, so the JSON is read.
#   - The output name is RESERVED with an atomic mkdir before the build, and the result
#     is staged next to it and moved in at the end. Checking that the name is free and
#     moving onto it minutes later left a window in which `mv` would nest the result
#     inside a directory that had appeared meanwhile.
#   - The zip sent to Apple is a submission container, not a deliverable (a bare Mach-O
#     cannot take a stapled ticket, measured on v2.7.0; see docs/release.md). It is built in a
#     rehearsal too, so a ditto or TMPDIR problem shows up before the real run.
#   - Everything below is one `{ ... }`. bash reads a script while it runs it, and this file
#     may be written again in place during the build; a group is read to its end first.
{
set -u
unset CDPATH   # with it, `cd <relative path>` can lead to another folder of that name

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BINARY_NAME="${BINARY_NAME:-safari-browser}"
NOTARIZE="${NOTARIZE:-0}"
NOTARY_PROFILE="${NOTARY_PROFILE:-che-mcps-notary}"
RELEASE_TIMESTAMP="${RELEASE_TIMESTAMP:-}"
DIST_DIR="${DIST_DIR:-dist}"
while [ "${#DIST_DIR}" -gt 1 ] && [ "${DIST_DIR%/}" != "$DIST_DIR" ]; do DIST_DIR="${DIST_DIR%/}"; done
ENTITLEMENTS="${ENTITLEMENTS:-Sources/SafariBrowser/Entitlements.plist}"
VERIFY_BIN="${VERIFY_BIN:-.build/verify-install-signature}"
VERSION_FILE="Sources/SafariBrowser/BuildVersion.swift"
INFO_PLIST="Sources/SafariBrowser/Info.plist"
ENTITLEMENT_KEY="com.apple.security.automation.apple-events"
# The entitlements a release carries, exactly, in the form `plutil -convert json` prints
# them. Changing Entitlements.plist without changing this line stops the release.
EXPECTED_ENTITLEMENTS_JSON='{"com.apple.security.automation.apple-events":true}'
EXPECTED_TEAM_ID="${EXPECTED_TEAM_ID:-}"

die() { echo "release: $*" >&2; exit 1; }

# A property list on stdin, printed as compact JSON; fails when it is not one.
entitlements_json() { plutil -convert json -o - - 2>/dev/null; }

# git variables of a caller (a hook exports GIT_DIR and GIT_INDEX_FILE) would point every
# check below at another repository, or at another index. These are the ones git itself
# calls local to a repository; GIT_CONFIG_GLOBAL, for one, is not among them.
GIT_VARIABLES="$(git rev-parse --local-env-vars)" || die "git rev-parse --local-env-vars failed"
# shellcheck disable=SC2086
unset $GIT_VARIABLES

# The commit of this run, read before anything that takes time.
COMMIT="$(git rev-parse --verify --quiet 'HEAD^{commit}')" || COMMIT=""

STAGE=""
ZIPDIR=""
WORK=""          # set only once THIS run created the folder of the isolated checkout
OUT=""
OUT_RESERVED=0   # 1 only once THIS run created $OUT with mkdir: a directory we did not create is never removed
cleanup() {
  # A directory that cannot be removed is reported: the staging directory and the zip
  # directory may hold a signed binary, and it must not be found later by accident. (The
  # isolated checkout holds an unsigned one; left behind, it stops the next run.)
  local d
  trap '' INT QUIT TERM HUP   # a second Ctrl-C must not stop the deletion half way
  for d in "$STAGE" "$ZIPDIR" "$WORK"; do
    [ -n "$d" ] && [ -e "$d" ] || continue
    rm -rf "$d" 2>/dev/null \
      || echo "release: could not remove $d (it may hold the release binary); delete it by hand" >&2
  done
  if [ "$OUT_RESERVED" = 1 ] && [ -n "$OUT" ]; then
    rm -rf "$OUT" 2>/dev/null \
      || echo "release: could not remove $OUT; delete it by hand before the next run" >&2
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 131' QUIT   # bash 3.2 does not run the EXIT trap for a signal that has no trap of its own
trap 'exit 143' TERM
trap 'exit 129' HUP

# --- preflight --------------------------------------------------------------------

for KNOB in BINARY_NAME DIST_DIR ENTITLEMENTS VERIFY_BIN NOTARY_PROFILE; do
  case "${!KNOB}" in
    -*) die "$KNOB must not start with '-' (got '${!KNOB}'): it would be read as an option." ;;
  esac
done
case "$BINARY_NAME" in
  */*|.|..) die "BINARY_NAME must be a plain file name, without '/' (got '$BINARY_NAME')." ;;
esac
# the other files of the output directory (macOS file names ignore case)
case "$(printf '%s' "$BINARY_NAME" | tr 'A-Z' 'a-z')" in
  provenance|package.resolved|notarization.json|dryrun-not-notarized) die "BINARY_NAME must not be the name of another file of the output (got '$BINARY_NAME')." ;;
esac
case "$VERIFY_BIN" in
  */*) ;;
  *) die "VERIFY_BIN must be a path containing '/' (got '$VERIFY_BIN'): a bare name would be looked up in PATH." ;;
esac

[ -n "${DEVELOPER_ID:-}" ] \
  || die "DEVELOPER_ID is unset. Name the Developer ID Application certificate (its SHA-1)."
[[ "$DEVELOPER_ID" =~ ^[0-9A-Fa-f]{40}$ ]] \
  || die "DEVELOPER_ID must be the 40-hex SHA-1 of the certificate (security find-identity -v -p codesigning), got '$DEVELOPER_ID'."
case "$NOTARIZE" in 0|1) ;; *) die "NOTARIZE must be 0 or 1 (got '$NOTARIZE')" ;; esac
case "$RELEASE_TIMESTAMP" in
  ""|none) ;;
  *) die "RELEASE_TIMESTAMP must be empty or 'none' (got '$RELEASE_TIMESTAMP')" ;;
esac
if [ "$NOTARIZE" = 1 ] && [ "$RELEASE_TIMESTAMP" = none ]; then
  die "NOTARIZE=1 needs a secure timestamp; RELEASE_TIMESTAMP=none is for offline rehearsals only."
fi

IDENTITIES="$(security find-identity -v -p codesigning 2>&1)" \
  || die "could not list code-signing identities: $IDENTITIES"
IDENTITY_LINE="$(printf '%s\n' "$IDENTITIES" | grep -Ei "^[[:space:]]*[0-9]+\)[[:space:]]+${DEVELOPER_ID}[[:space:]]" | head -1)"
[ -n "$IDENTITY_LINE" ] \
  || die "DEVELOPER_ID '$DEVELOPER_ID' is not a valid identity in the keychain."
case "$IDENTITY_LINE" in
  *'"Developer ID Application:'*) ;;
  *) die "identity $DEVELOPER_ID is not a \"Developer ID Application\" certificate: $IDENTITY_LINE" ;;
esac
TEAM_SHAPE='\(([A-Z0-9]{10})\)"[[:space:]]*$'
[[ "$IDENTITY_LINE" =~ $TEAM_SHAPE ]] || die "could not read the team ID from the identity: $IDENTITY_LINE"
TEAM_ID="${BASH_REMATCH[1]}"

# Same rule as stamp-version.sh: the repository root, or `git describe` may walk up
# into some other repository and produce a tag that is not ours.
TOP="$(git rev-parse --show-toplevel 2>/dev/null)" && TOP="$(cd "$TOP" 2>/dev/null && pwd -P)"
[ -n "${TOP:-}" ] && [ "$TOP" = "$(pwd -P)" ] || die "run this from the repository root."

# The team pin. Only the EXPECTED_TEAM_ID line of .env is read; the file is not sourced.
FILE_TEAM_ID=""
if [ -f .env ]; then
  ENV_LINE="$(grep -E '^[[:space:]]*(export[[:space:]]+)?EXPECTED_TEAM_ID=' .env | tail -1)"
  # quotes, blanks and a CR are dropped; whatever is left has to pass the shape check below
  FILE_TEAM_ID="$(printf '%s' "${ENV_LINE#*=}" | tr -d "\"' \t\r")"
fi
if [ -n "$EXPECTED_TEAM_ID" ] && [ -n "$FILE_TEAM_ID" ] && [ "$EXPECTED_TEAM_ID" != "$FILE_TEAM_ID" ]; then
  die "EXPECTED_TEAM_ID is '$EXPECTED_TEAM_ID' in the environment and '$FILE_TEAM_ID' in .env; make them agree (or unset one)."
fi
EXPECTED_TEAM_ID="${EXPECTED_TEAM_ID:-$FILE_TEAM_ID}"
[ -n "$EXPECTED_TEAM_ID" ] \
  || die "EXPECTED_TEAM_ID is not set: the team ID a release must be signed by. Write the line
  EXPECTED_TEAM_ID=<the 10-character team ID>
into .env at the repository root (git ignores it), or pass it in the environment.
(The identity you named is of team $TEAM_ID; check that against the team you release under, do not just copy it.)"
PIN_SHAPE='^[A-Z0-9]{10}$'
[[ "$EXPECTED_TEAM_ID" =~ $PIN_SHAPE ]] \
  || die "EXPECTED_TEAM_ID must be a 10-character team ID (A-Z and 0-9), got '$EXPECTED_TEAM_ID'."
[ "$TEAM_ID" = "$EXPECTED_TEAM_ID" ] \
  || die "identity $DEVELOPER_ID is of team $TEAM_ID, but releases are pinned to team $EXPECTED_TEAM_ID (EXPECTED_TEAM_ID). Name the right certificate; nothing was built or signed."

DIRTY="$(git status --porcelain --untracked-files=all)" || die "git status failed"
[ -z "$DIRTY" ] || die "the working tree is not clean; a release is built from a commit, not from edits:
$(printf '%s\n' "$DIRTY" | head -5)"
# Untracked files under Sources/ are compiled whether or not git ignores them (an entry in
# .git/info/exclude, a global excludes file, .gitignore). A Finder .DS_Store is not code.
HIDDEN="$(git ls-files --others -- Sources Package.swift)" || die "git ls-files failed"
HIDDEN="$(printf '%s\n' "$HIDDEN" | grep -v -e '^$' -e '/\.DS_Store$')"
[ -z "$HIDDEN" ] || die "untracked files under Sources/ (git may be ignoring them, SwiftPM still compiles them) would ship under the tag's name:
$(printf '%s\n' "$HIDDEN" | head -5)"

FLAGGED="$(git ls-files -v -- Sources Package.swift)" || die "git ls-files failed"
FLAGGED="$(printf '%s\n' "$FLAGGED" | grep -v -e '^$' -e '^H ')"
[ -z "$FLAGGED" ] || die "tracked files under Sources/ are marked skip-worktree or assume-unchanged, so git status cannot see edits to them:
$(printf '%s\n' "$FLAGGED" | head -5)
(git update-index --no-skip-worktree / --no-assume-unchanged <path> to clear the flag)"

[ -n "$COMMIT" ] || die "could not resolve HEAD to a commit"
TAGS="$(git tag --points-at "$COMMIT" --list 'v[0-9]*')" || die "git tag failed"
TAG_COUNT="$(printf '%s\n' "$TAGS" | grep -c .)"
[ "$TAG_COUNT" -ge 1 ] || die "HEAD is not on a release tag (v[0-9]*). Tag the commit first, then build."
[ "$TAG_COUNT" -eq 1 ] || die "HEAD carries $TAG_COUNT release tags and git would pick one without telling you; keep exactly one:
$TAGS"
TAG="$TAGS"
TAG_SHAPE='^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'
[[ "$TAG" =~ $TAG_SHAPE ]] || die "tag '$TAG' is not of the form vX.Y.Z (optionally -prerelease)."
case "$(printf '%s' "$TAG" | tr 'A-Z' 'a-z')" in
  *-dryrun) die "tag '$TAG' ends in -DRYRUN (in some case), the suffix of rehearsal output directories; pick another name." ;;
esac
# The full ref: a branch may carry the tag's name.
check_tag() {
  [ "$(git rev-parse --verify --quiet "refs/tags/$TAG^{commit}")" = "$COMMIT" ] \
    || die "$TAG no longer points at $COMMIT, the commit of this run."
}
check_tag

[ -f "$ENTITLEMENTS" ] || die "entitlements file not found: $ENTITLEMENTS"
FILE_ENTITLEMENTS="$(entitlements_json < "$ENTITLEMENTS")" \
  || die "could not read $ENTITLEMENTS as a property list."
[ "$FILE_ENTITLEMENTS" = "$EXPECTED_ENTITLEMENTS_JSON" ] \
  || die "the entitlements in $ENTITLEMENTS are not exactly the ones a release is signed with:
  expected: $EXPECTED_ENTITLEMENTS_JSON
  found:    $FILE_ENTITLEMENTS
(if the change is meant, change EXPECTED_ENTITLEMENTS_JSON in scripts/release.sh in the same reviewed commit)"
[ -x "$VERIFY_BIN" ] || die "install-signature guard not built: $VERIFY_BIN (make $VERIFY_BIN)"
[ -f Package.resolved ] || die "there is no Package.resolved here, so the build would take whatever dependency versions are newest today.
Make it with: swift package resolve
(git ignores the file; the release is built with exactly the versions it names, and carries a copy)"

if [ "$NOTARIZE" = 1 ]; then
  echo "→ asking Apple with the keychain profile $NOTARY_PROFILE"
  PROBE="$(xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" 2>&1)" \
    || die "notarytool cannot use the keychain profile '$NOTARY_PROFILE':
$PROBE
(set it up once with: xcrun notarytool store-credentials $NOTARY_PROFILE — see docs/release.md)"
  OUT="$DIST_DIR/$TAG"
  # Asked now, with the user's configuration: that is what their `git push` will go by.
  ORIGIN_URL="$(git remote get-url --push origin 2>/dev/null)" || ORIGIN_URL=""
else
  OUT="$DIST_DIR/$TAG-DRYRUN"
fi

mkdir -p .build || die "cannot create .build"
# A signal between the mkdir and the assignment would leave a folder that cleanup does not
# know of, and that stops the next run; it is held back for these few lines.
PENDING=""
trap 'PENDING=130' INT; trap 'PENDING=131' QUIT; trap 'PENDING=143' TERM; trap 'PENDING=129' HUP
# Ctrl-C reaches mkdir too, which could make the folder and still end as failed.
(trap '' INT QUIT TERM HUP; exec mkdir .build/release-checkout) 2>/dev/null && WORK=".build/release-checkout"
trap 'exit 130' INT; trap 'exit 131' QUIT; trap 'exit 143' TERM; trap 'exit 129' HUP
[ -z "$PENDING" ] || exit "$PENDING"
[ -n "$WORK" ] \
  || die ".build/release-checkout already exists (or cannot be created): another release is being built here, or one was killed. Delete it if no release is running."

# A path that goes down and up again may lead through the release checkout, and no longer be there afterwards.
DIST_REST="$DIST_DIR/"
while case "$DIST_REST" in ../*|./*|/*) true ;; *) false ;; esac; do DIST_REST="${DIST_REST#*/}"; done
case "/$DIST_REST" in */../*) die "DIST_DIR must not go up (..) after a folder (got '$DIST_DIR')." ;; esac
[ ! -L "$DIST_DIR" ] || die "$DIST_DIR is a symlink; the result would be written outside the repository."
mkdir -p "$DIST_DIR" || die "cannot create $DIST_DIR"
# By identity and not by name: the file system may take other letters for the same folder.
ABOVE="$(cd "$DIST_DIR" && pwd -P)" && [ -n "$ABOVE" ] || die "cannot enter $DIST_DIR"
while :; do
  [ ! "$ABOVE" -ef "$WORK" ] || die "DIST_DIR is inside $WORK, which is deleted at the end of the run."
  [ ! "$ABOVE" -ef .build ] || die "DIST_DIR is inside .build, which may be cleaned while Apple looks at the binary; the result would be lost."
  [ "$ABOVE" != / ] || break
  ABOVE="$(dirname "$ABOVE")"
done
# Reserve the output name now. mkdir is atomic, so a second run of the same tag is refused
# here, and the final move cannot land inside a directory that appeared during the build.
mkdir "$OUT" 2>/dev/null || die "$OUT already exists (or cannot be created); remove it deliberately if you mean to rebuild."
OUT_RESERVED=1
STAGE="$(mktemp -d "$DIST_DIR/.staging.XXXXXX")" || die "cannot create a staging directory in $DIST_DIR"
SHIPPED="$STAGE/$BINARY_NAME"

# --- build ------------------------------------------------------------------------

SRC="$WORK/src"
# From here on git reads no configuration or attributes of the user or the system: a
# smudge/clean pair there changes files on checkout, and git status still reports nothing.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1
# The attributes file git reads by default, and the hooks of core.hooksPath: one could add files.
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.attributesFile GIT_CONFIG_VALUE_0=/dev/null GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1=/dev/null
echo "→ copying $TAG into $SRC"
# --template=: no hooks of the user's template directory either. Checked out by commit: --branch would prefer a branch of the tag's name.
{ git clone --quiet --template= --no-recurse-submodules --no-checkout -- "$TOP" "$SRC" \
  && git -c advice.detachedHead=false -C "$SRC" checkout --quiet --detach "$COMMIT"; } 2>"$WORK/clone.log" \
  || die "could not make a copy of $TAG: $(cat "$WORK/clone.log")"
# What else the run takes from the live checkout is taken now, once: it may change meanwhile.
cp Package.resolved "$WORK/Package.resolved" && cp "$WORK/Package.resolved" "$SRC/Package.resolved" \
  && cp "$ENTITLEMENTS" "$WORK/Entitlements.plist" && cp -p "$VERIFY_BIN" "$WORK/verify-install-signature" && mkdir "$WORK/swiftpm-config" || die "could not prepare $SRC"
[ "$(entitlements_json < "$WORK/Entitlements.plist")" = "$EXPECTED_ENTITLEMENTS_JSON" ] \
  || die "$ENTITLEMENTS changed while this run was starting."
# `make release-signed` rebuilds the guard when needed; this script can be run without make.
for GUARD_SOURCE in scripts/verify-install-signature.swift Sources/SafariBrowser/Utilities/SignatureAssessment.swift scripts/build-signature-guard.py; do
  [ ! "$GUARD_SOURCE" -nt "$WORK/verify-install-signature" ] || die "$VERIFY_BIN is older than $GUARD_SOURCE (make $VERIFY_BIN)"
done
sha256_of() { # file
  local line; line="$(shasum -a 256 < "$1")" || return 1
  [[ "${line%% *}" =~ ^[0-9a-f]{64}$ ]] && printf '%s' "${line%% *}"
}
RESOLVED_HASH="$(sha256_of "$WORK/Package.resolved")" || die "could not hash Package.resolved"
SWIFTPM_CONFIG="$(cd "$WORK/swiftpm-config" && pwd -P)" || die "could not prepare $WORK"

# Is the copy still the tag's commit, with nothing changed or added?
check_copy() { # when
  local head changed
  head="$(git -C "$SRC" rev-parse HEAD)" || die "could not read HEAD of $SRC"
  [ "$head" = "$COMMIT" ] || die "$SRC is at $head $1, not at $COMMIT ($TAG)"
  changed="$(git -C "$SRC" status --porcelain --untracked-files=all)" || die "git status failed in $SRC"
  [ -z "$changed" ] || die "$SRC changed $1:
$(printf '%s\n' "$changed" | head -5)"
}
check_copy "before the build"
[ ! -e "$SRC/.swiftpm/configuration" ] && [ ! -L "$SRC/.swiftpm/configuration" ] || die "$TAG tracks .swiftpm/configuration, which can redirect a dependency to another place; a release is not built with it."
# Sources, manifests, build scripts: a link anywhere may be one of them. channel/ is no part of the build.
LINKS="$(git -C "$SRC" ls-files -s -- . ':(exclude)channel')" || die "git ls-files failed in $SRC"
LINKS="$(printf '%s\n' "$LINKS" | grep '^120000 ')"
[ -z "$LINKS" ] || die "$TAG tracks symbolic links that the build would follow, to a file that may not be the tag's:
$LINKS"
# The identifier the signature is held to is the one of the code that is built.
BUNDLE_ID_SHAPE='^[A-Za-z0-9][A-Za-z0-9.-]*$'
BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw -o - "$SRC/$INFO_PLIST" 2>/dev/null)" && [[ "$BUNDLE_ID" =~ $BUNDLE_ID_SHAPE ]] \
  || die "CFBundleIdentifier in $INFO_PLIST of $TAG is not a plain identifier (got '$BUNDLE_ID')."
# The linker embeds that file, and --version does not show it: an earlier version would ship unseen (#672).
# cmp reads the value itself: $() would drop a NUL and a newline at the end (#725).
bundle_version() { plutil -extract CFBundleVersion raw -expect string -n -o - "$SRC/$INFO_PLIST" 2>/dev/null; }
if ! bundle_version | cmp -s - <(printf %s "${TAG#v}"); then
  TYPE="$(plutil -type CFBundleVersion "$SRC/$INFO_PLIST" 2>/dev/null)" || TYPE=""
  case "$TYPE" in
    string) FOUND="'$(bundle_version | LC_ALL=C cat -et)'" ;;
    "") FOUND="missing" ;;
    *) FOUND="of type $TYPE, not a string," ;;
  esac
  die "CFBundleVersion is $FOUND in $INFO_PLIST of $TAG; it has to be '${TAG#v}'.
Set it there, commit, and put the tag on that commit. Nothing was built."
fi

# --config-path: an empty folder, so no mirrors.json or registries.json of this user
# redirects a dependency. SWIFTPM_BUILD_DIR would move the products out of the copy, and
# SWIFT_EXEC would compile with another compiler than the one PROVENANCE names.
BUILD=(env -u SWIFTPM_MIRROR_CONFIG -u SWIFTPM_BUILD_DIR -u SWIFT_EXEC -u SWIFT_EXEC_MANIFEST swift build -c release --arch arm64 --arch x86_64
       --force-resolved-versions --config-path "$SWIFTPM_CONFIG")
# where it is built, so a tool that picks the toolchain per folder picks the same one
toolchain() {
  (cd "$SRC" && swift --version 2>/dev/null) || die "swift --version failed"
  (cd "$SRC" && xcrun --sdk macosx --show-sdk-version 2>/dev/null) || die "could not read the SDK version"
}
TOOLCHAIN="$(toolchain)" || exit 1
echo "→ building $TAG (Universal)"
(cd "$SRC" && ./scripts/stamp-version.sh "$VERSION_FILE" -- "${BUILD[@]}") \
  || die "build failed"
check_copy "during the build"
for PINS in "$WORK/Package.resolved" "$SRC/Package.resolved"; do
  [ "$(sha256_of "$PINS")" = "$RESOLVED_HASH" ] || die "Package.resolved changed during the build ($PINS)."
done
# Now, because the clone is deleted before Apple looks at the binary.
cp "$WORK/Package.resolved" "$STAGE/Package.resolved" || die "could not keep the Package.resolved to deliver"
BIN_DIR="$(cd "$SRC" && "${BUILD[@]}" --show-bin-path)" || die "could not locate the build products"
TOOLCHAIN_AFTER="$(toolchain)" || exit 1
[ "$TOOLCHAIN_AFTER" = "$TOOLCHAIN" ] || die "the toolchain changed during the build, so which one compiled the binary is not known:
before: $TOOLCHAIN
after:  $TOOLCHAIN_AFTER"
SDK_VERSION="$(printf '%s\n' "$TOOLCHAIN" | tail -1)"
SWIFT_VERSION="$(printf '%s\n' "$TOOLCHAIN" | sed '$d')"
check_tag
[ -x "$BIN_DIR/$BINARY_NAME" ] || die "no $BINARY_NAME in $BIN_DIR"

ARCHS="$(lipo -archs "$BIN_DIR/$BINARY_NAME")" || die "lipo could not read $BIN_DIR/$BINARY_NAME"
for want in arm64 x86_64; do
  case " $ARCHS " in
    *" $want "*) ;;
    *) die "the build is missing the $want slice (it has: $ARCHS)" ;;
  esac
done

# --- sign and verify --------------------------------------------------------------

cp "$BIN_DIR/$BINARY_NAME" "$SHIPPED" && chmod +x "$SHIPPED" || die "could not stage the binary"

TIMESTAMP_FLAG="--timestamp"
[ "$RELEASE_TIMESTAMP" = none ] && TIMESTAMP_FLAG="--timestamp=none"
echo "→ signing"
codesign --force --options runtime "$TIMESTAMP_FLAG" \
         --sign "$DEVELOPER_ID" \
         --entitlements "$WORK/Entitlements.plist" \
         "$SHIPPED" \
  || die "codesign failed"

codesign --verify --strict --verbose=2 "$SHIPPED" \
  || die "codesign --verify rejected the signed binary"
"$WORK/verify-install-signature" --require-shape "Developer ID" --require-entitlement "$ENTITLEMENT_KEY" "$SHIPPED" \
  || die "the signed binary does not meet the install-signature contract (see above)"
# What the signature carries, not what the file said: each slice's entitlements, exactly.
# With --xml and `-` codesign writes the property list alone to stdout (the Executable=
# line goes to stderr), and it is parsed by plutil, not matched as text.
for want in arm64 x86_64; do
  SLICE_XML="$(codesign -d --architecture "$want" --entitlements - --xml "$SHIPPED" 2>/dev/null)" \
    || die "codesign could not display the entitlements of the $want slice"
  [ -n "$SLICE_XML" ] || die "the $want slice of the signed binary carries no entitlements"
  SLICE_ENTITLEMENTS="$(printf '%s' "$SLICE_XML" | entitlements_json)" \
    || die "could not read the entitlements of the $want slice as a property list"
  [ "$SLICE_ENTITLEMENTS" = "$EXPECTED_ENTITLEMENTS_JSON" ] \
    || die "the $want slice of the signed binary does not carry exactly the expected entitlements:
  expected: $EXPECTED_ENTITLEMENTS_JSON
  found:    $SLICE_ENTITLEMENTS"
done
# The identifier and the team, as a requirement the signature itself must satisfy. It is
# the designated requirement `make install-signed` produces, with the team pinned: the
# two `exists` clauses are the markers of a Developer ID certificate, subject.OU is the team.
PINNED_REQUIREMENT="identifier \"$BUNDLE_ID\" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"$EXPECTED_TEAM_ID\""
codesign --verify --strict --all-architectures -R="$PINNED_REQUIREMENT" "$SHIPPED" \
  || die "the signed binary is not '$BUNDLE_ID' signed by a Developer ID of team $EXPECTED_TEAM_ID; it does not satisfy:
  $PINNED_REQUIREMENT"
REPORTED="$("$SHIPPED" --version 2>&1)" \
  || die "the signed binary could not report its version: $REPORTED"
[ "$REPORTED" = "$TAG" ] || die "the binary reports '$REPORTED', expected '$TAG'"
# Nothing below needs the clone. It goes now and not at the end: .build may be cleaned while
# Apple looks at the binary, and a folder of that name is then another release's.
rm -rf "$WORK" 2>/dev/null && WORK=""

# --- what it was built from ---------------------------------------------------------

PROVENANCE="tag: $TAG
commit: $COMMIT
swift: $(printf '%s' "$SWIFT_VERSION" | tr '\n' ' ')
macos-sdk: $SDK_VERSION
package-resolved-sha256: $RESOLVED_HASH"
for want in arm64 x86_64; do
  SHOWN="$(codesign -d -vvv --architecture "$want" "$SHIPPED" 2>&1)" || SHOWN=""
  CDHASH="$(printf '%s\n' "$SHOWN" | sed -n 's/^CDHash=//p')"
  [[ "$CDHASH" =~ ^[0-9a-f]{40}$ ]] || die "codesign did not show the cdhash of the $want slice"
  PROVENANCE="$PROVENANCE
cdhash-$want: $CDHASH"
done

# The binary Apple gets should be the one that was rehearsed. The files themselves differ
# (the timestamp of the signature), so what they were built from and the cdhashes are
# compared. A difference is the maintainer's to judge: a new Xcode is one.
if [ "$NOTARIZE" = 1 ]; then
  REHEARSED="$DIST_DIR/$TAG-DRYRUN/PROVENANCE"
  if [ ! -f "$REHEARSED" ] || [ ! -r "$REHEARSED" ] || [ -L "$REHEARSED" ] || [ -L "$DIST_DIR/$TAG-DRYRUN" ]; then
    echo "→ there is no record of a rehearsal of $TAG to compare with ($REHEARSED is not there, or no file that can be read)"
  elif CHANGED="$(diff <(grep -v '^sha256: ' "$REHEARSED") <(printf '%s\n' "$PROVENANCE"))"; then
    echo "→ same as the rehearsal: commit, toolchain, dependencies and cdhashes"
  else
    echo "release: warning: this build differs from the rehearsal of $TAG (< rehearsal, > this build):
$CHANGED" >&2
  fi
fi

# --- the submission zip (built in a rehearsal too) --------------------------------

ZIPDIR="$(mktemp -d "${TMPDIR:-/tmp}/release-submit.XXXXXX")" || die "cannot create a submission directory"
ZIP="$ZIPDIR/$BINARY_NAME.zip"
# Not --keepParent (Apple's example is for .app bundles): given a bare file it archives
# the containing directory too, here a random temp name. Without --norsrc --noextattr
# a ._<name> AppleDouble entry rides along. Measured with ditto on macOS 27.
ditto -c -k --norsrc --noextattr "$SHIPPED" "$ZIP" || die "could not zip the binary for submission"

# --- notarize ---------------------------------------------------------------------

if [ "$NOTARIZE" = 1 ]; then
  check_tag
  echo "→ submitting to Apple (waiting for the verdict)"
  RESULT="$(xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)"
  SUBMIT_RC=$?
  SUBMISSION_ID="$(printf '%s' "$RESULT" | plutil -extract id raw -o - - 2>/dev/null)"
  STATUS="$(printf '%s' "$RESULT" | plutil -extract status raw -o - - 2>/dev/null)"

  if [ "$SUBMIT_RC" -ne 0 ] || [ "$STATUS" != "Accepted" ]; then
    echo "release: notarization was not accepted (status: ${STATUS:-unreadable}, exit: $SUBMIT_RC)" >&2
    printf '%s\n' "$RESULT" >&2
    if [ -n "$SUBMISSION_ID" ]; then
      echo "--- notarytool log $SUBMISSION_ID ---" >&2
      xcrun notarytool log "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" >&2 || true
    else
      echo "release: the answer carried no readable submission id, so no log was fetched;" >&2
      echo "         find the submission with: xcrun notarytool history --keychain-profile $NOTARY_PROFILE" >&2
    fi
    exit 1
  fi
  # Said at once: anything that fails after this point removes the output, and the
  # submission id is then the only way back to what Apple accepted.
  echo "→ notarization accepted (submission ${SUBMISSION_ID:-<no id in the answer>})"
  check_tag
  printf '%s\n' "$RESULT" > "$STAGE/NOTARIZATION.json" || die "could not record the notarization result"
else
  printf 'This build was signed but never submitted for notarization. Do not upload it as a release.\n' \
    > "$STAGE/DRYRUN-NOT-NOTARIZED" || die "could not write the dry-run marker"
fi

# --- publish the directory --------------------------------------------------------

HASH_LINE="$(shasum -a 256 < "$SHIPPED")" || die "could not compute the checksum"
HASH="${HASH_LINE%% *}"
[[ "$HASH" =~ ^[0-9a-f]{64}$ ]] || die "shasum did not produce a SHA-256 (got '$HASH_LINE')"
printf '%s\n' "$HASH" > "$STAGE/$BINARY_NAME.sha256" || die "could not write the checksum"
printf '%s\nsha256: %s\n' "$PROVENANCE" "$HASH" > "$STAGE/PROVENANCE" || die "could not write what the binary was built from"
[ "$(sha256_of "$STAGE/Package.resolved")" = "$RESOLVED_HASH" ] || die "the Package.resolved to deliver is not the one of the start."

# bash runs a trap only after the foreground command returns, so a signal that arrives
# during the move used to reach the cleanup with $OUT still marked as reserved, and the
# finished result was deleted. Until the reservation is cleared a signal is remembered
# instead and honoured right after. (If the move itself is killed, `die` runs and the
# partial output is removed as before.)
PENDING_SIGNAL=""
trap 'PENDING_SIGNAL=130' INT
trap 'PENDING_SIGNAL=131' QUIT
trap 'PENDING_SIGNAL=143' TERM
trap 'PENDING_SIGNAL=129' HUP
mv "$STAGE"/* "$OUT"/ || die "could not move the result into $OUT"
OUT_RESERVED=0
rmdir "$STAGE" 2>/dev/null
STAGE=""
trap 'exit 130' INT
trap 'exit 131' QUIT
trap 'exit 143' TERM
trap 'exit 129' HUP
[ -z "$PENDING_SIGNAL" ] || exit "$PENDING_SIGNAL"
chmod 755 "$OUT"

echo "✓ $OUT"
if [ "$NOTARIZE" = 1 ]; then
  PRERELEASE=""
  case "$TAG" in *-*) PRERELEASE=" --prerelease" ;; esac
  # gh picks its own default repository; name the one `origin` points at, so the push and
  # the release go to the same place. Only a github.com owner/name of plain characters
  # is used; anything else is left out and said.
  REPO_SLUG=""
  ORIGIN_URL="${ORIGIN_URL%/}"; ORIGIN_URL="${ORIGIN_URL%.git}"
  # The host, not a folder of that name in the path: scheme://[user@]github.com[:port]/o/r, or [user@]github.com:o/r.
  # A host means the same in capital letters.
  ORIGIN_SHAPE='^([a-z+]+://([^/@]+@)?github\.com(:[0-9]+)?/|([^/@:]+@)?github\.com:)([a-z0-9_.-]+)/([a-z0-9_.-]+)$'
  shopt -s nocasematch
  [[ "$ORIGIN_URL" =~ $ORIGIN_SHAPE ]] && REPO_SLUG="${BASH_REMATCH[5]}/${BASH_REMATCH[6]}"
  shopt -u nocasematch
  REPO_FLAG=""
  [ -n "$REPO_SLUG" ] && REPO_FLAG=" --repo $(printf '%q' "$REPO_SLUG")"
  echo
  echo "Next — you run these. This script never tags, pushes or calls gh."
  echo "(No line below carries a trailing comment: zsh without interactivecomments would"
  echo "pass it on as arguments. What a command must show is said on the line after it.)"
  echo "The tag $TAG is commit $COMMIT. Push it and check that the remote shows the same"
  echo "commit BEFORE creating the release (for an annotated tag the commit is on the line"
  echo "ending in ^{}; the other line is the tag object). --verify-tag makes gh refuse a tag"
  echo "that is not on the remote (otherwise it creates one at the tip of the default branch):"
  printf '  git push origin refs/tags/%q\n' "$TAG"   # in full: a branch may have the tag's name
  # TAG passed TAG_SHAPE ([0-9A-Za-z.-] only), so plain single quotes are safe and readable here
  # The push goes to the push address of origin; `ls-remote origin` would ask its fetch address, which can be another.
  ASK="origin"; [ -n "$REPO_SLUG" ] && ASK="https://github.com/$REPO_SLUG.git"
  printf "  git ls-remote %s 'refs/tags/%s' 'refs/tags/%s^{}'\n" "$ASK" "$TAG" "$TAG"
  echo "  (the commit it shows for the tag must be $COMMIT)"
  echo "Just before uploading, check that the files are still the ones this run produced:"
  printf '  shasum -a 256 %q\n' "$OUT/$BINARY_NAME"
  echo "  (it must print $HASH)"
  printf '  gh release create %q --verify-tag%s%s %q %q --title %q --notes %q\n' \
    "$TAG" "$PRERELEASE" "$REPO_FLAG" "$OUT/$BINARY_NAME" "$OUT/$BINARY_NAME.sha256" "$TAG" \
    "Signed with a Developer ID, team $TEAM_ID. To check a download, see docs/release.md (Checking a downloaded copy)."
  [ -n "$REPO_SLUG" ] \
    || echo "  (origin is not a github.com remote, so the line names no repository: add --repo <owner>/<name> before running it)"
else
  echo "  dry run: signed with a real identity, but nothing was submitted for notarization."
  if [ "$RELEASE_TIMESTAMP" != none ]; then
    echo "  (the signature's hash did go to Apple's timestamp server; RELEASE_TIMESTAMP=none avoids that)"
  fi
fi
exit 0
}
