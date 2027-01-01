INSTALL_DIR = $(HOME)/bin
BINARY_NAME = safari-browser

# E2E harnesses read $SAFARI_BROWSER_BIN (falling back to ~/bin). Default it to
# the freshly-built debug binary so `make test-e2e*` always exercises CURRENT
# source instead of a possibly weeks-stale installed ~/bin. Override to test
# another build, e.g. the installed artifact:
#   SAFARI_BROWSER_BIN=$(INSTALL_DIR)/$(BINARY_NAME) make test-e2e
SAFARI_BROWSER_BIN ?= .build/debug/$(BINARY_NAME)
export SAFARI_BROWSER_BIN

.PHONY: test-native-upload-harness
.PHONY: test-repository-tracking test-stamp-version test-release test-strict-build
.PHONY: test-data-interruption test-mutation-gate test-daemon-executor test-daemon-peer-disconnect test-dialog-harness test-install-atomic test-signature-entrypoint
.PHONY: build build-debug install install-signed release-signed clean \
        verify-developer-id verify-install-signature \
        test test-unit test-smoke test-all test-install-signature \
        test-install-signature-strict \
        test-e2e test-e2e-profile test-tab-focus test-daemon-parity test-dialog test-exec-script test-mark-tab test-save-pdf test-save-pdf-webkit test-upload-frame-webkit test-csp test-target-identity test-reference-edges

# The release build is wrapped so the binary learns its own version (#278).
# scripts/stamp-version.sh writes `git describe` into the tracked placeholder
# for the duration of the compile and puts the placeholder back afterwards.
build:
	scripts/stamp-version.sh Sources/SafariBrowser/BuildVersion.swift -- swift build -c release

# Behavior tests for the stamping wrapper (no Safari, no real build). Under /bin/bash,
# the bash 3.2 that stamp-version.sh's own #! names: with a newer bash first on PATH the
# suite passed while one of its cases failed under 3.2 (#311).
test-stamp-version:
	/bin/bash scripts/stamp-version-test.sh

# Behavior tests for the release script (#280). swift, codesign and notarytool are
# replaced by shims: no certificate, no network, no real build.
test-release:
	/bin/bash scripts/release-test.sh

# The signature guard. Swift, not shell: it reads the Security framework
# directly, so the designated requirement is an OBJECT rather than text
# scraped out of codesign's human-readable diagnostics. Five rounds of review
# broke five successive text-parsing versions — the last two with nothing more
# exotic than a real third-party app and a filename containing a newline. See
# the header of the script for the full history. (#119)
# Compiled, not `swift scripts/...`. Round 6: when the swift driver could not
# compile the script — which happens on this machine whenever swiftly's
# toolchain leads PATH and .build was made by another — the driver exits 1,
# and 1 is the documented verdict "this binary is ad-hoc, run install-signed".
# A user with the wrong PATH order was told their Developer ID binary was
# ad-hoc. Compiling separates the two: a compile failure is a build failure
# here, loudly, and never reaches the exit-code contract. It also stops the
# test suite recompiling the same file twenty times.
VERIFY_BIN = .build/verify-install-signature
VERIFY_SIG = $(VERIFY_BIN)

$(VERIFY_BIN): scripts/verify-install-signature.swift Sources/SafariBrowser/Utilities/SignatureAssessment.swift scripts/build-signature-guard.py
	@mkdir -p .build
	@python3 scripts/build-signature-guard.py --output $@ || { echo "✗ could not compile the signature guard — this is a build"; \
	  echo "  failure, not a verdict about any binary. Check that swift can compile:"; \
	  echo "    python3 scripts/build-signature-guard.py --output /tmp/verify-install-signature"; exit 1; }

build-debug:
	swift build

# Local dev install, ad-hoc signed. Fast iteration for work that does not need
# Full Disk Access.
#
# Re-signing after the copy matters: TCC keys a grant to the binary's code
# signature, so an unsigned copy is a different subject and starts with no
# permissions. (#98)
#
# But an ad-hoc signature is not merely "weaker" — its designated requirement
# IS the content hash (`designated => cdhash H"..."`), so EVERY rebuild
# invalidates any Full Disk Access grant this binary was given, silently. For
# `history` / `bookmarks` / `cloud-tabs` / `downloads` / `settings show --host`
# use `install-signed` instead. (#119)
#
# Installs through a temporary file and lands it with `mv`. Two reasons, both
# learned the hard way:
#
#   - `cp` over the canonical path writes IN PLACE, reusing the inode, and
#     macOS caches code-signature validation per inode. Overwriting an inode
#     still held open by a running process (the persistent daemon holds one for
#     up to its 600s idle timeout) makes the NEXT launch die with "load code
#     signature error 2" — SIGKILL, exit 137, no readable error. `mv` is a
#     rename: the destination gets a fresh inode. (#121)
#   - Writing the canonical path first also means a failed signing leaves a
#     broken binary on $PATH with the working one already gone.
install: build
	@mkdir -p "$(INSTALL_DIR)"
	@set -e; \
	 STAGE=$$(mktemp "$(INSTALL_DIR)/$(BINARY_NAME).XXXXXX"); \
	 trap 'rm -f "$$STAGE"' EXIT; \
	 cp .build/release/$(BINARY_NAME) "$$STAGE"; \
	 chmod +x "$$STAGE"; \
	 { codesign --force --sign - \
	       --entitlements Sources/SafariBrowser/Entitlements.plist \
	       "$$STAGE" 2>/dev/null \
	   || codesign --force --sign - "$$STAGE" 2>/dev/null; } \
	   || { echo "✗ ad-hoc signing failed — refusing to install"; exit 1; }; \
	 WANT=$$(shasum -a 256 < "$$STAGE" | awk '{print $$1}'); \
	 mv -f "$$STAGE" "$(INSTALL_DIR)/$(BINARY_NAME)"; \
	 GOT=$$(shasum -a 256 < "$(INSTALL_DIR)/$(BINARY_NAME)" | awk '{print $$1}'); \
	 [ "$$WANT" = "$$GOT" ] || { \
	   echo "✗ another install landed a different binary at the same moment."; \
	   echo "  What is on \$$PATH is not what this run built. Nothing was rolled"; \
	   echo "  back: the other binary may well be the one you want, and deleting"; \
	   echo "  someone else's completed install would be the worse mistake."; \
	   echo "  Re-run this target if you did want this one."; \
	   exit 1; }; \
	 echo "✓ Installed $(BINARY_NAME) to $(INSTALL_DIR)/$(BINARY_NAME) (ad-hoc)"; \
	 true
	@echo "  ⚠ A Full Disk Access grant on this binary will NOT survive the next"
	@echo "    rebuild. For history / bookmarks / cloud-tabs / downloads / settings show --host, use:"
	@echo "      DEVELOPER_ID=<cert-sha1> make install-signed"
	@echo "  Next: $(BINARY_NAME) setup   # grant Accessibility / Screen Recording"

# Fail fast when DEVELOPER_ID is missing. Left-most dependency of the signed
# targets so a missing env var aborts before the ~30s release build.
#
# Serial make only. Under `make -j` the build runs concurrently with this check
# and has already started by the time it fails — measured, not assumed. The
# guard still aborts the target; it just no longer saves you the build.
verify-developer-id:
	@test -n "$(DEVELOPER_ID)" || { echo "DEVELOPER_ID is unset — the SHA-1 of your Developer ID Application certificate"; \
	  echo "  (security find-identity -v -p codesigning); see docs/release.md"; exit 1; }

# Install with a Developer ID signature. This is the path to a Full Disk Access
# grant that SURVIVES rebuilds: the designated requirement names an identity
# (`identifier ... and certificate leaf[subject.OU] = "<team>"`) rather than a
# content hash, so re-running this target does not invalidate the grant. (#119)
#
# Notarization is deliberately NOT part of this. It is for distributing to OTHER
# people; your own certificate launches fine on your own Mac, and requiring it
# here would drag in NOTARY_PROFILE and a 2–10 minute round-trip.
#
# The identifier comes from Sources/SafariBrowser/Info.plist — Package.swift
# links it in with `-sectcreate __TEXT __info_plist`, and codesign reads
# CFBundleIdentifier from there. Changing THAT string changes the designated
# requirement and silently invalidates existing grants; the filename does not.
# An earlier version of this recipe passed `--identifier` to "pin the current
# value", which was both redundant and harmful: it made this target's identifier
# a second source of truth outside Info.plist, so editing
# Info.plist could have made signing paths emit different requirements from
# one source tree — the exact silent invalidation the pin claimed to prevent.
#
# Installs through a temporary file in $(INSTALL_DIR) and only replaces the
# existing binary once signing AND verification have passed. Writing to the
# canonical path first meant a failed signing (cert missing, keychain locked,
# entitlement check failing) left an unsigned binary on $PATH with the
# known-good one already deleted — and macOS SIGKILLs unsigned binaries that
# call osascript, so the failure mode was not "no FDA" but "the CLI is dead".
install-signed: verify-developer-id build $(VERIFY_BIN)
	@mkdir -p "$(INSTALL_DIR)"
	@set -e; \
	 STAGE=$$(mktemp "$(INSTALL_DIR)/$(BINARY_NAME).XXXXXX"); \
	 trap 'rm -f "$$STAGE"' EXIT; \
	 cp .build/release/$(BINARY_NAME) "$$STAGE"; \
	 chmod +x "$$STAGE"; \
	 codesign --force --options runtime \
	          --sign "$(DEVELOPER_ID)" \
	          --entitlements Sources/SafariBrowser/Entitlements.plist \
	          "$$STAGE"; \
	 $(VERIFY_SIG) --require-shape "Developer ID" \
	               --require-entitlement com.apple.security.automation.apple-events \
	               "$$STAGE" \
	   || { echo "✗ refusing to install — see above"; exit 1; }; \
	 WANT=$$(shasum -a 256 < "$$STAGE" | awk '{print $$1}'); \
	 mv -f "$$STAGE" "$(INSTALL_DIR)/$(BINARY_NAME)"; \
	 GOT=$$(shasum -a 256 < "$(INSTALL_DIR)/$(BINARY_NAME)" | awk '{print $$1}'); \
	 [ "$$WANT" = "$$GOT" ] && LANDED_OURS=1 || LANDED_OURS=0; \
	 $(VERIFY_SIG) --require-shape "Developer ID" \
	               --require-entitlement com.apple.security.automation.apple-events \
	               "$(INSTALL_DIR)/$(BINARY_NAME)" >/dev/null \
	   || { echo "✗ the binary now on \$$PATH does not meet install-signed's contract."; \
	        echo "  Nothing was rolled back — see the diagnosis above and decide."; \
	        exit 1; }; \
	 [ "$$LANDED_OURS" = 1 ] || { \
	   echo "✗ another install landed at the same moment. What is on \$$PATH is not"; \
	   echo "  what this run built — it does meet the contract, so it was left alone."; \
	   echo "  Re-run this target if you wanted this build specifically."; \
	   exit 1; }; \
	 echo "✓ Installed $(BINARY_NAME) to $(INSTALL_DIR)/$(BINARY_NAME) (Developer ID)"; \
	 true
	@echo "  ℹ Grant Full Disk Access ONCE to $(INSTALL_DIR)/$(BINARY_NAME);"
	@echo "    it persists while the signing identity and designated requirement stay the same."
	@echo "  Next: $(BINARY_NAME) setup   # grant Accessibility / Screen Recording"

# A binary to give to OTHER people: Universal, Developer ID signed with a secure
# timestamp, and with NOTARIZE=1 accepted by Apple's notary service (#280). What it
# does that install-signed deliberately does not: build both architectures, sign with
# --timestamp, run the notarization round-trip, and refuse to build from anything but
# a clean tree whose HEAD carries exactly one release tag.
#
# NOTARIZE defaults to 0 so that typing this target by accident submits nothing for
# notarization: you get dist/<tag>-DRYRUN/, signed for real but marked as not notarized.
# (Signing still asks Apple's timestamp server for a timestamp; RELEASE_TIMESTAMP=none
# avoids that for an offline run.) `DEVELOPER_ID=<sha1> NOTARIZE=1 make release-signed`
# is the documented one-shot form, so NOTARIZE is deliberately accepted from the
# environment as well as the command line.
# The logic is in scripts/release.sh (tested by `make test-release`); it never tags,
# pushes or calls gh. One-time setup and the steps after it: docs/release.md.
#
# `env -u` drops variables the script reads as private knobs (the tests use them) so an
# ENTITLEMENTS or DIST_DIR exported for some other project cannot change what is signed
# or where it lands. make itself passes command-line variables through to recipes.
# EXPECTED_TEAM_ID (the team a release must be signed by, #310) is not dropped: the
# script takes it from the environment or from the git-ignored .env, and refuses without it.
NOTARIZE ?= 0
NOTARY_PROFILE ?= che-mcps-notary
release-signed: verify-developer-id $(VERIFY_BIN)
	env -u ENTITLEMENTS -u DIST_DIR -u BINARY_NAME \
	  DEVELOPER_ID="$(DEVELOPER_ID)" NOTARIZE="$(NOTARIZE)" NOTARY_PROFILE="$(NOTARY_PROFILE)" \
	  VERIFY_BIN="$(VERIFY_BIN)" scripts/release.sh

# Is the installed binary's grant rebuild-proof? Reads only — no certificate,
# no Full Disk Access, no Safari.
#
# Note: make reports its own failure code (2) for any recipe error, so the
# guard's distinct codes do not survive this wrapper — run $(VERIFY_SIG) <path>
# directly to tell them apart, and read their meanings from the header of
# scripts/verify-install-signature.swift, which is the one place they are
# defined. This comment used to restate them and drifted: it still said
# "2 unreadable" after round 7 moved unreadable to 70 and gave 2 to unsigned,
# i.e. it had inverted. Non-zero still means "not provably durable", which is what CI
# needs; run $(VERIFY_SIG) <path> directly to tell them apart.
verify-install-signature: $(VERIFY_BIN)
	@$(VERIFY_SIG) "$(INSTALL_DIR)/$(BINARY_NAME)"

test-install-signature: $(VERIFY_BIN)
	./Tests/install-signature-test.sh

# Requires a local Developer ID; writes only test fixtures in temporary installs.
test-install-atomic: $(VERIFY_BIN)
	python3 Tests/install-atomic-test.py --guard $(VERIFY_BIN) --mutation-check

test-signature-entrypoint:
	python3 Tests/signature-entrypoint-test.py

# ── CI-safe tiers (no live Safari required) ──────────────────────────
test:
	python3 scripts/run-unit-tests.py

test-repository-tracking:
	python3 Tests/repository-tracking-test.py

# Sources and the tests, compiled with warnings as errors; on failure every warning is
# listed (#438). Its builds are in .build/strict*, so the usual .build is not rebuilt. A
# newer toolchain can turn it red with warnings of its own: that is meant to be seen, and
# the message names the toolchain.
test-strict-build:
	bash scripts/strict-build-test.sh
	bash scripts/strict-build.sh

test-unit:
	python3 Tests/unit-runner-test.py
	python3 scripts/run-unit-tests.py

# Smoke: run the real binary's CLI contract (help/parse/validation errors)
# WITHOUT Safari — ArgumentParser + our custom main() resolve before any
# AppleScript. Fast, deterministic, CI-safe.
test-smoke: build-debug
	./Tests/smoke-test.sh

# The same suite, refusing to pass on a partial run. Use this on a machine that
# holds both a Developer ID and a non-Developer-ID identity; it is what this
# repo's own verification runs, and what a change to the guard must be checked
# against. `make test-all` deliberately does not gate on it — see below.
# ALLOW_INCOMPLETE= is passed explicitly, not merely left unset. Round 7: this
# target's entire strictness was "we do not set it" — but it is an environment
# variable, so a shell that had exported it (which is what `test-all` does, one
# target above) handed it straight through, and `strict` accepted a partial run
# with rc=0. A target whose guarantee can be switched off by the caller's
# environment does not have that guarantee.
test-install-signature-strict: $(VERIFY_BIN)
	@ALLOW_INCOMPLETE= bash Tests/install-signature-test.sh

# Does the signature suite actually DETECT the fixes it contains? Reverts each
# `// @mutant(...)` declaration in the guard one at a time and requires the suite
# to go red on a named assertion.
#
# Not folded into test-all, and not into test-install-signature-strict: it
# compiles the guard and runs the whole suite once per mutant (~18 runs, minutes,
# both signing identities required). It is the gate a change to the guard OR to
# the suite must pass — the one that would have caught, in round 1, what took
# until round 10 to measure: nine rounds of a green 35-assertion suite that could
# not tell half of its own subject's fixes from their absence.
#
# A new fix to the guard should arrive with a declaration. The gate cannot
# enforce that (see its header); reviewers can.
test-mutation-gate:
	./Tests/mutation-gate.sh

# Everything that runs on any machine, with or without a signing identity.
#
# ALLOW_INCOMPLETE is set here on purpose. The signature suite needs BOTH a
# Developer ID and a non-Developer-ID identity in the keychain to run every
# case; with fewer it skips the ones that need them and says so. (The number
# is not restated here — this comment and README each carried a different
# wrong one until round 8, both written by the round that had just fixed two
# other stale restatements.) Round 6 measured
# `make test-all` going red on a machine holding only a Developer ID — which
# is exactly the configuration #119 tells you to have — and on a plain clone
# by anyone without an Apple Developer account, for whom README says `make
# install` is the right target. That is round 1's defect verbatim: the fix for
# a review finding turned the green-build gate red for the population the
# change serves.
#
# The suite still names every case it could not run, and `make
# test-install-signature-strict` refuses to pass on a partial run — that is
# the target to use on a machine that has both identities, and the one this
# repo's own verification uses.
test-all: test-native-upload-harness test-stamp-version test-release test-performance-trace test-repository-tracking test-unit test-smoke test-daemon-executor test-daemon-peer-disconnect test-daemon-socket-dir test-dialog-harness test-signature-entrypoint test-data-interruption test-mcp test-mcp-termination test-command-pacing test-background-dialog-harness test-current-dialog-harness
	@ALLOW_INCOMPLETE=1 $(MAKE) --no-print-directory test-install-signature
	@$(MAKE) --no-print-directory test-strict-build
	@echo "✓ unit + smoke + install-signature + strict build green"

# ── Live-Safari tiers (local only — Safari must be running) ──────────
# Each depends on build-debug + runs against $SAFARI_BROWSER_BIN (the fresh
# debug binary by default; see the top-of-file override note).
test-e2e: build-debug
	./Tests/e2e-test.sh

# Multi-profile filter e2e (#47/#51). Needs ≥2 Safari profiles configured;
# auto-skips (exit 77) when the setup is absent.
test-e2e-profile: build-debug
	./Tests/e2e-profile.sh

# `tab focus` live tab-switch (#45). Opens a throwaway window; auto-skips
# (exit 77) when the binary isn't installed.
test-tab-focus: build-debug
	./Tests/e2e-tab-focus.sh

test-daemon-parity: build-debug
	./Tests/e2e-daemon-parity.sh

# #126: a blocking dialog is announced on the first stderr line by every
# targeting command, and js fails fast. Stages its own alert in a throwaway
# tab and dismisses it by name; skips (exit 77) without Accessibility or when
# another dialog is already up.
test-dialog: build-debug
	./Tests/e2e-dialog.sh

test-exec-script: build-debug
	./Tests/e2e-exec-script.sh

test-mark-tab: build-debug
	./Tests/e2e-mark-tab.sh

# #338: opens a foreground Safari window; needs E2E_SAVE_PDF_OK=1. Not during a call.
test-save-pdf: build-debug
	./Tests/e2e-save-pdf.sh

# #338: the page script on a real WebKit (an off-screen WKWebView), with no Safari.
# The second step is the case the e2e cannot run: no access to Safari's folders, as without Full Disk Access.
# Safari refuses Apple events from a sandboxed process, so this one is the command against a fake page.
test-save-pdf-webkit:
	SAVE_PDF_WEBKIT=1 swift test --filter TabPDFWebKitTests
	sandbox-exec -p '(version 1)(allow default)(deny file-read* (subpath "$(HOME)/Library/Containers/com.apple.Safari"))' \
		xcrun xctest -XCTest SafariBrowserTests.SavePDFCommandTests/testTheOutputLineHasNoQuery .build/debug/SafariBrowserTests.xctest 2>&1 \
		| grep 'Executed 1 test, with 0 failures'

# #396: upload --js --frame on a real WebKit (an off-screen WKWebView), with no Safari and no server.
test-upload-frame-webkit:
	UPLOAD_WEBKIT=1 swift test --filter UploadFrameWebKitTests

# #76: js on strict-CSP pages (eval-free wrappers) + interaction commands.
test-csp: build-debug
	./Tests/e2e-csp.sh

# #79: identity-anchored refs survive z-order churn (window-id + guard + retry).
test-target-identity: build-debug
	./Tests/e2e-target-identity.sh

# #83 / #96: only runs when a 0-tab front window or a modal sheet happens to be
# present — neither can be created safely on demand. Skips otherwise.
test-reference-edges: build-debug
	./Tests/e2e-reference-form-edges.sh

clean:
	rm -rf .build

# #130: bounded, Safari-free production daemon and compiled-handle regression.
test-daemon-executor: build-debug
	./Tests/daemon-executor-regression.sh

test-daemon-peer-disconnect: build-debug
	python3 Tests/daemon-peer-disconnect-test.py

# #138: error/skip boundaries without touching Safari.
test-dialog-harness:
	python3 Tests/dialog-harness-test.py

# Synthetic fixtures only; production memory snapshot code is interrupted.
test-data-interruption:
	python3 Tests/data-snapshot-interruption.py

# Metadata-generated MCP facade; uses only help and non-GUI validation paths.
.PHONY: test-mcp
test-mcp: build-debug
	SAFARI_BROWSER_TEST_WORKER_MODE=persistent python3 Tests/mcp-stdio.py
	SAFARI_BROWSER_TEST_WORKER_MODE=isolated python3 Tests/mcp-stdio.py

.PHONY: test-mcp-termination
test-mcp-termination: build-debug
	python3 Tests/mcp-termination-test.py

.PHONY: test-command-pacing
test-command-pacing: build-debug
	python3 Tests/command-pacing-test.py

.PHONY: test-daemon-socket-dir
test-daemon-socket-dir: build-debug
	python3 Tests/daemon-socket-dir-test.py

.PHONY: test-background-dialog-harness test-background-dialog
test-background-dialog-harness:
	python3 Tests/background-dialog-harness-test.py

test-background-dialog: build-debug
	python3 Tests/e2e-background-dialog.py

.PHONY: test-dialog-listing
test-dialog-listing: build-debug
	python3 Tests/e2e-background-dialog.py --check-listing

.PHONY: test-current-dialog-harness test-current-dialog
test-current-dialog-harness:
	python3 Tests/current-dialog-harness-test.py

test-current-dialog: build-debug
	python3 Tests/e2e-current-dialog.py

.PHONY: test-performance-trace benchmark-performance
test-performance-trace: build-debug
	python3 Tests/performance-trace-cli-test.py
	python3 Tests/benchmark-performance-test.py

# Safe fixed scenarios only. GUI queries require explicit --live on the script.
benchmark-performance: build-debug
	python3 scripts/benchmark-performance.py --binary "$(SAFARI_BROWSER_BIN)" --timing both

# Pure harness checks; live Safari acceptance always requires --live-gui.
test-native-upload-harness:
	python3 Tests/native-upload-harness-test.py
