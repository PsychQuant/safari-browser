# safari-browser

macOS native browser automation CLI via Safari + AppleScript.

**Your browser, your session.** Unlike headless Chromium tools, safari-browser controls the Safari you already use — localStorage, cookies, SSO sessions, 2FA tokens all persist. No login scripts, no cookie injection, no auth management.

## Why safari-browser?

| | Headless tools (Playwright, etc.) | safari-browser |
|---|---|---|
| **Login state** | Fresh browser every time | **Permanently logged in** |
| **Bot detection** | Frequently blocked by banks, social media | **Real Safari — undetectable** |
| **2FA / SSO** | Must handle every time | **Session already verified** |
| **User visibility** | Hidden Chromium instance | **Your Safari — watch and intervene anytime** |
| **macOS integration** | None | **Keychain, iCloud cookies, Safari Extensions** |

### When to use

Judge the risk before you open a page. Trying it headless first to see whether the site
refuses does not work: by then the visit is recorded against your address, account or
institution. Go through these in order; the first "yes" decides the tool. Row 3 does
not choose a tool, it adds a step, and it holds whichever tool the other rows choose:
answer it also when row 2 already said yes.

| | Question | If yes |
|---|---|---|
| 1 | Could the site harm you? A link you cannot account for, a host that is not who it claims to be, a browser warning, a page that wants something installed or allowed | Not Safari, which holds your signed-in sessions. Stop and find out first |
| 2 | Could the visit harm you? A login or personal data; journal publishers and the databases that host their articles, banks and payments, social media, for reading as well as downloading; a site known to refuse automated visits | safari-browser |
| 3 | More than 10 pages or files from one host? | Read the site's policy first |
| 4 | Do you need to see it? Working on the page together with a script, or a capture for someone else or for the record | safari-browser |
| 5 | Can you say who runs the site, and why it is low risk? | A headless tool (agent-browser, Playwright) |
| | None of rows 1, 2, 4 and 5 | A headless tool in a session of its own, reading only |

The full procedure is [OptimalBrowser/optimal-browser](https://github.com/OptimalBrowser/optimal-browser).
safari-browser needs a Mac; where it cannot run and a row asks for it, stop rather than fall back to headless.

A full-page screenshot of a headless tool can miss content: `agent-browser screenshot --full` and
Playwright CLI leave a cross-origin iframe outside the viewport blank and report success (agent-browser
0.29.1 and 0.45.1, `@playwright/cli` 0.1.27, measured on a local page 2026-12-19, #384; first seen on a public
Google Sites page 2026-11-16). Make the viewport as tall as the page and take an ordinary screenshot, or use
Chrome itself with a tall window (`--headless=new --screenshot --window-size=1100,<height>`, which showed the
whole of that page), then look at the image: a page that lays itself out by the height of the window can still
be cut off.

### Use cases

- **Enterprise SaaS** (Notion, Slack, JIRA) — SSO session persists
- **Banking & finance** — banks block headless browsers
- **Social media** (Facebook, Instagram, X) — bot detection immune
- **AI + human collaboration** — user watches AI work, takes over anytime
- **2FA / MFA sites** — already authenticated in Safari
- **Extract API tokens** — `safari-browser js "localStorage.getItem('token')"`

## MCP stdio

Run `safari-browser mcp` from an MCP client using the installed executable's
absolute path. The server provides all 87 public CLI leaf commands,
including `help`, `setup` and daemon controls. Names follow the command path:
`wait` becomes `safari.wait`, and `tab focus` becomes `safari.tab.focus`.
Hidden commands and the MCP transport are excluded. The catalog and input
schemas come from the running ArgumentParser metadata; no separate command
implementation or hand-maintained tool list is used.

For a client's stdio server configuration, substitute your actual home path:

```json
{
  "command": "/Users/YOUR_NAME/bin/safari-browser",
  "args": ["mcp", "--timeout", "300"]
}
```

Tool arguments have optional `options`, `positionals` and UTF-8 `stdin` fields;
required CLI arguments remain required in their generated schema. Values stay
strings because the metadata does not expose trustworthy Swift scalar types.
A flag's `true` adds that flag and `false` omits it. CLI defaults, value ranges,
mutually exclusive options and target checks still apply. For example:

```json
{
  "name": "safari.wait",
  "arguments": {"positionals": {"milliseconds": "0"}}
}
```

The server supports MCP **2026-07-28** per-request metadata, plus legacy
**2025-06-18** and **2025-11-25** initialization. Modern requests include
`params._meta["io.modelcontextprotocol/protocolVersion"]` and
`params._meta["io.modelcontextprotocol/clientCapabilities"]`; `server/discover`
reports capabilities and versions. Legacy clients send `initialize`, then
`notifications/initialized`. `tools/list` returns at most 50 tools and an opaque
`nextCursor`; pass it as the next request's `cursor`. Only the tools capability
is advertised. [MCP versioning](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning).

By default, `--worker-mode persistent` lazily starts one supervisor and one
reusable CLI worker. Each call parses a fresh command and receives separate
stdin/stdout/stderr, trace and dialog-probe state. Healthy sequential calls reuse
the actual worker process. `--worker-mode isolated` explicitly selects a fresh
worker for every call, with its own lifetime supervisor. Idle persistent workers exit after 30 seconds;
`--worker-idle-timeout` accepts a finite value from 0.001 to 86400 seconds.
Within MCP, command subprocesses use POSIX spawn to inherit that worker’s process
group from creation. Ordinary CLI subprocesses keep the existing Foundation
launcher. This prevents nested `exec` and external commands from escaping MCP
cancellation; an explicitly started daemon detaches into its own group.
Workers use direct execution rather than implicit daemon routing; explicit daemon
tools retain their usual behavior. CLI output cannot enter the MCP protocol
stream. Results preserve separate `stdout` and `stderr` objects containing
`encoding` (`utf-8` or `base64`) and `data`, plus `exit_code`, `capture_complete`
and `failure`. Text content presents diagnostics before stdout. A nonzero exit,
failed capture or transport limit produces `isError: true`. The output schema
describes this common capture envelope; command-specific JSON remains in stdout.
`capture_complete` describes capture, not command success. An isolated worker's
executable-identity rejection is a fully captured CLI error (exit 64, `isError:
true`); a persistent pre-dispatch identity rejection also sets `failure` and
`capture_complete: false`. Both require restarting the server, never replaying
the failed request automatically.

There is one active tool call per server. Other calls receive a busy error
stating that they were not executed; ping, discovery and cancellation remain
available. The default timeout is 300 seconds (`--timeout` accepts 0.001–86400).
Pending replies are bounded to 64 frames and 16 MiB, including the frame being
written; reaching that queue limit closes the transport. Input processing and
EOF cleanup do not wait for the client to drain stdout. Limits are 2 MiB per
captured output stream, 4 MiB for stdin and 8 MiB per RPC frame. Oversized or incomplete command capture is a tool error, never a successful
silent truncation. Closing stdin means shutting down the transport: EOF cancels
active and idle workers and discards pending replies. Keep stdin open until you receive
the matching complete response. A missing or interrupted reply leaves the outcome
unknown, regardless of the server process’s exit status, and must not trigger an
automatic retry. Cancellation stops its process group and suppresses the active call’s response. Cancellation that arrives after
a call has completed and submitted its final response has no effect, including
when that response is still queued for delivery. Cancellation cannot undo earlier
effects or an explicitly started persistent daemon. Calls are never retried automatically.
After a crash, only a later distinct call can create a new worker, after cleanup
is confirmed. Unconfirmed cleanup prevents additional workers from starting.
Calls near the OS argument/environment size limit, or whose private encoding
exceeds the transport cap, select supervised one-shot execution before dispatch.
They preserve kernel admission and the same invocation deadline; this is not a
retry of a failure. Cancellation can race command startup during the bounded
grace period; it does not guarantee that an admitted command never starts.
The one-shot supervisor retains pending TERM from process creation and rejects
CLI startup when cancellation is observed before its final spawn check. The
check and kernel spawn are not atomic; cancellation arriving between them may
still allow brief execution. A CLI born after that TERM may only receive the
later KILL. Already-running CLI children receive TERM normally, preserving their
cleanup grace and the independent lease monitor. Pending checks remain on the
bootstrap's initial main thread because Darwin exposes thread-specific pending signals.
A persistent timeout may retain `exit_code: null` if no correlated completion
arrives. Isolated mode reports the actual signal status when its record is
available, otherwise null. Both outcomes remain incomplete errors and must not
be replayed automatically. The same one-shot owner is retained across calls: a cleanup
failure blocks both another one-shot and a new persistent pair. Userspace cleanup
returns within its configured budget while retaining an unconfirmed reservation;
lost ownership stops further signaling and requires restarting the server.

Restart the server after updating its executable: workers check the loaded
Mach-O build UUID before running a command, including nested CLI calls. The host
and a warm persistent worker also inspect the executable at the launch path
before dispatch. A missing, malformed or changed image invalidates the runner
until the server is restarted. This
check is build consistency, not additional code-signing trust. MCP does not grant
Accessibility, Automation, Screen Recording or Full Disk Access; the existing
installation and permission requirements still apply. Tool metadata does not
establish user authorization for a browser action.

`make test-mcp` checks both persistent and isolated modes, real stdio, every public
help route and representative CLI parity without operating Safari UI or querying personal databases. It does not
claim live GUI side-effect coverage for all tools.

## Install

```bash
git clone https://github.com/PsychQuant/safari-browser.git
cd safari-browser
make install
```

Binary installs to `~/bin/safari-browser`. Ensure `~/bin` is in your `$PATH`.

**Requirements:** macOS 15+, Safari, Swift 6.0+

### Which build is this? (#278)

```bash
safari-browser --version    # v2.6.0-31-gd454d7c
```

The string is `git describe --tags --match 'v[0-9]*' --always --dirty` taken when the binary was built, so it maps back to a release tag or a commit; a `-dirty` suffix means tracked files had uncommitted changes. It is stamped by `make build` (and so by `make install` and `make install-signed`). A binary built with a bare `swift build`, or from a source archive without `.git`, prints `unknown`. `--version` reports the binary you ran; it does not ask the persistent daemon, which keeps running the older binary until it is restarted.

### Install a release binary (#280)

Releases made with `make release-signed` are Universal (arm64 and x86_64), signed with a
Developer ID, notarized by Apple, and print their tag for `--version`. **v2.7.0 is the
first release made this way**; v2.6.0 and older are ad-hoc signed, arm64 only, and cannot
say which build they are, so the steps below apply from v2.7.0 on.

Run this in the folder you downloaded `safari-browser` and `safari-browser.sha256` to, with
`<TEAM_ID>` replaced by the signing team ID:

```bash
test "$(shasum -a 256 < safari-browser | awk '{print $1}')" = "$(cat safari-browser.sha256)" \
  && chmod +x safari-browser \
  && codesign --verify --strict -R='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "<TEAM_ID>"' safari-browser \
  && mkdir -p ~/bin && mv safari-browser ~/bin/
```

The checksum only catches a damaged download. The `codesign` line pins the file to a
Developer ID certificate of the team you name; it is no stronger than the team ID you
compare with: the release notes name it, but they travel with the file, so compare it with
one you got some other way. Whether Apple notarized it cannot be confirmed from the command
line for a bare binary (`spctl` says "Unnotarized" even for a notarized release, measured
on v2.7.0); `docs/release.md` explains each check and what has not been observed yet.
A Full Disk Access grant is keyed to the binary's path and its signature's designated
requirement; installed at the same path (`~/bin/safari-browser`), a release binary shares
both with an `install-signed` build from the same identity, so the grant *should* carry
over; that has not been observed yet (see `docs/release.md`). Replacing an ad-hoc
`make install` build means granting Full Disk Access, Accessibility and Screen Recording
again.

How a release is made, and what has not been measured about it: [`docs/release.md`](docs/release.md).

### Update an installed release (#314)

```bash
safari-browser self-update --check          # reports; downloads and writes nothing
safari-browser self-update --check --json   # {"installed":…,"latest":…,"status":…}
safari-browser self-update                  # replaces this binary, no prompt
```

`self-update` downloads the latest release's `safari-browser` and `safari-browser.sha256`,
checks the sha256, and requires the new binary to be a Developer ID build with the hardened
runtime that **satisfies the installed binary's designated requirement**: the binary you
already run is the trust anchor, not the release page. It then checks that the new binary
prints the release tag, keeps the old one as `<binary>.previous` (a hard link, put in place
before the new binary), and renames the new one into place. Any failure leaves the installed
binary as it was. Only one `self-update` runs at a time per install directory, and a run
started from a binary that another update has since replaced refuses. A run killed midway
can leave a `.safari-browser.self-update.XXXXXX` file in the install directory; the next run
that takes the update lock (one that finds an update to install) removes it. A `.safari-browser.self-update-lock` file stays in the
install directory; it is how runs exclude each other.

Afterwards it stops every daemon in the default socket directory (restart with
`safari-browser daemon start`). A daemon it does not see (started with `--socket-dir`
elsewhere, or from another `TMPDIR`) keeps running the **old** binary until you stop it
(before #304 it also kept answering this CLI, because the handshake could not tell the builds
apart). A running
`safari-browser mcp` server refuses tool calls until it is restarted.

It refuses when the installed binary is not a Developer ID build (`make install` is
ad-hoc signed), and it does not replace a development build at or past the latest tag
(`--check` says `ahead`). **v2.7.0 has no `self-update`**: install a later release once by
hand as above. To roll back: `mv ~/bin/safari-browser.previous ~/bin/safari-browser`. The
designated requirement is what a Full Disk Access grant is keyed to, so the grant is
expected to carry over; that has not been observed yet. `self-update` is not offered as an
MCP tool.

### Which install target? (#119)

`sign-developer-id` has been removed (#123). It signed the build directory without
installing; use `DEVELOPER_ID=<cert-sha1> make install-signed` for a signed install.
The runtime FDA guidance and the standalone guard now share `SignatureAssessment`
and read Security framework objects. Filename text cannot establish signing identity.
A durable grant survives rebuilds only while the signing identity and designated
requirement remain the same (#122).


The choice is not "dev vs release" — it is **whether you will use `history`,
`bookmarks`, `cloud-tabs`, `downloads`, or `settings show --host`**, the commands
that read `~/Library/Safari/` and therefore need Full Disk Access.

| | `make install` | `make install-signed` |
|---|---|---|
| Signature | ad-hoc | Developer ID (needs `DEVELOPER_ID`, a certificate SHA-1) |
| Designated requirement | `cdhash H"…"` — the content hash | `identifier … and certificate leaf[subject.OU] = "…"` |
| Full Disk Access grant | **dies on the next rebuild**, silently | survives rebuilds and version bumps |
| Everything else (Accessibility, Screen Recording, all other commands) | works | works |

**Switching between the two re-grants everything, once.** TCC keys every grant
to the signature, so moving a binary from ad-hoc to Developer ID (or back)
makes it a different subject: the Accessibility and Screen Recording grants you
already gave do not carry over, and macOS may leave the stale entry visible in
System Settings while the new subject has nothing. Remove the old entry and add
it again after switching. This is a one-time cost — after that, the Developer
ID side stops re-asking on every rebuild, which is the whole point.

```bash
DEVELOPER_ID=<cert-sha1> make install-signed
```

TCC stores the *designated requirement*, not the path. An ad-hoc signature's
requirement **is** the content hash, so rebuilding produces a binary the old
grant no longer matches — not revoked, not an error, just no longer applying to
anything. There is no warning at the moment it breaks.

Check which state you are in at any time:

```bash
make verify-install-signature
# or against any path:  make .build/verify-install-signature && \
#                       .build/verify-install-signature <path>
```

"Cannot hold a durable grant" has several causes and they need different
fixes, so the answer is an exit code rather than a yes/no:

Codes `0`–`7` are statements about the binary. Anything else is a failure to
make one, and is deliberately kept outside that range:

| | meaning | what to do |
|---|---|---|
| `0` | the requirement names an identity and the binary satisfies it | nothing |
| `1` | the signature is ad-hoc, so the requirement is the content hash | `make install-signed` |
| `2` | no code signature at all | `make install-signed` |
| `3` | **the signature does not validate**, so TCC will not honour a grant on it. The message carries macOS's own description of the fault and only prescribes a reinstall for paths this project installs | reinstall (ours); investigate (anyone else's) |
| `4` | valid seal, but the binary **cannot satisfy the requirement it advertises**, so a grant recorded against it never applies | `make install-signed` |
| `5` | a requirement shape the tool does not recognise — it **cannot tell** | inspect it yourself |
| `6` | `--require-shape` was given and the shape is a **different, also durable** one — install-signed's contract, not a fault in the binary | sign with the identity that target expects |
| `7` | `--require-entitlement` was given and the signature does not carry it | re-sign with the entitlements plist |
| `64` | **usage error** — bad flags. Nothing was inspected | fix the command |
| `70` | **the check could not run** — unreadable file, API failure, no `HOME`. Not a verdict | fix the environment |

That last split is the sixth round's doing. `2` used to mean both "this binary
is unsigned" and "the check could not run", `4` absorbed two contract failures
whose documented meaning is the opposite of what happened, and a flag missing
its value reached `fatalError` — which the shebang form surfaced as `5`,
"unrecognised shape, inspect it yourself", about a binary that was never
opened. A caller cannot act on a code that means three things.

Direct execution of `./scripts/verify-install-signature.swift` also uses the shared
build helper; a build failure returns 70 and is not an ad-hoc verdict. Use the
compiled guard for repeated checks rather than invoking the source with `swift`.

The guard validates every architecture in a universal binary for both its seal
and requirement, so damage to a non-native slice is rejected too (#139).

The guard is **compiled** (`make .build/verify-install-signature`) from the shared
assessment and CLI wrapper by `scripts/build-signature-guard.py`, rather than
run as `swift scripts/...` for the same reason: the swift driver exits `1` when
it cannot compile the script, and `1` is the verdict "this binary is ad-hoc".
On a machine where `swiftly` leads `PATH` and `.build` was made by another
toolchain — this one, as it happens — that told the user their Developer ID
binary was ad-hoc. A compile failure is now a build failure, loudly, and never
reaches the exit-code contract.

`5` is deliberate, and it is the part worth explaining. The tool answers from
the Security framework rather than from `codesign`'s printed output: validity
is an `OSStatus`, and the designated requirement is a `SecRequirement`
*object*, handed straight back to the API to ask whether this binary satisfies
it. Text appears in one place only — deciding whether the requirement is one
of the shapes a standard `codesign` invocation emits. Anything outside that
set gets "I don't know".

Both halves of that are the lesson of five review rounds. The first four tried
to judge arbitrary requirements by searching their text, and each round
produced a requirement that walked past the previous rule — a keyword inside a
quoted identifier, a negated clause, an extra conjunct. The requirement
language has string literals, boolean operators and negation; grep sees none
of them.

The fifth round broke the replacement without constructing anything exotic at
all. `codesign --verify` describes a bundle's unsigned *subcomponent* with the
words "not signed at all", so a properly Developer ID signed application came
back as unsigned. It describes bundle resource damage as "a sealed resource is
missing or invalid", which says nothing about the executable's own seal — two
applications that run fine were declared SIGKILL-bound, with a `rm -f`
prescription attached. And `codesign -d -r-` writes `Executable=<path>` into
the same stream the requirement is read from, so a filename containing a
newline injects a `designated =>` line of the caller's choosing: two
byte-identical copies of `/bin/ls`, opposite verdicts.

None of those were failures of pattern-writing. They were failures of treating
a human-readable diagnostic as a data interface. Hence Swift, and hence the
narrowness: the tool no longer reads requirements it was not taught, and says
so instead of guessing.

### Running the signature suite

`make test-install-atomic` additionally exercises both actual install recipes in
temporary directories, including a running holder of the old inode and failed
signing/verification. It requires a local Developer ID, reports missing identity
as incomplete, and never replaces your installed CLI.


`make test-all` runs it with `ALLOW_INCOMPLETE=1`, because the suite needs
**two** signing identities in the keychain — a Developer ID and a
non-Developer-ID one — to exercise every case. With fewer it skips the cases
that need them, and names every one it could not run.

(How many that is is deliberately not written here. Round 8 found this
sentence and the Makefile's each carrying a different wrong number, both
introduced by the round that had just fixed two other stale restatements of a
fact defined elsewhere. The suite counts them at runtime; a copy in prose
cannot.)

```bash
make test-all                          # needs no signing identity; partial runs allowed, and announced
make test-strict-build                 # Sources and tests with warnings as errors; part of test-all
make test-install-signature-strict     # refuses to pass on a partial run
make test-mutation-gate                # does the suite DETECT the fixes it contains?
```

`make test-mutation-gate` is the one to run when changing the guard **or the
suite**. It reverts each fix declared `// @mutant(...)` in the guard, one at a
time, and requires the suite to go red on a named assertion that was green
before. A fix the suite cannot detect the loss of is reported as a surviving
mutant, and a survivor fails the gate.

It exists because being green was not evidence. After nine review rounds the
suite held 35 green assertions, and reverting the guard's fixes one at a time —
measured, not argued — left it at 35/35 for **eight of sixteen**. Each round had
added assertions for the instance it had just fixed; none had asked whether those
assertions could see the fix removed.

A new fix to the guard should arrive with a declaration. The gate cannot enforce
that — a fix can be one character, and no extraction tells a line that closes a
review finding from any other line — so it is a review obligation, stated here,
in the suite's header, and in the gate's.

It is deliberately not part of `make test-all`: it compiles the guard and runs
the whole suite once per mutant, and needs both identities.

Use the strict target when changing the guard. `make test-all` deliberately
does not gate on it: round 6 measured the non-strict suite going red on a
machine holding **only** a Developer ID — the exact configuration this section
tells you to have — and on a plain clone by anyone without an Apple Developer
account, for whom `make install` is the right target. A green-build gate that
fails the people the feature serves is worse than one that tells them what it
skipped.

(`make verify-install-signature` collapses every failure to make's own exit 2;
run `.build/verify-install-signature <path>` directly to tell them apart.)

Without a Developer ID certificate, `make install` is still the right choice —
the other three permissions are unaffected. You will simply need to re-grant
Full Disk Access after each rebuild if you use the local-data commands.

## Quick Start

```bash
# Open the page. It stays behind the tab you are looking at, and the flags that name it are printed
TAB=($(safari-browser open "https://example.com"))   # --window-id 4711 --tab-in-window 3

# Discover interactive elements
safari-browser snapshot "${TAB[@]}"
# @e1  input[type="email"]  #login-email  placeholder="Email"
# @e2  input[type="password"]  placeholder="Password"
# @e3  button  "Sign In"

# Interact using @refs or CSS selectors
safari-browser fill @e1 "user@example.com" "${TAB[@]}"
safari-browser fill @e2 "secret" "${TAB[@]}"
safari-browser click @e3 "${TAB[@]}"

# Wait for navigation
safari-browser wait --for-url "dashboard" "${TAB[@]}"

# Extract data
safari-browser get text "h1" "${TAB[@]}"
TOKEN=$(safari-browser js "localStorage.getItem('token')" "${TAB[@]}")
```

## Commands

### Navigation

```bash
safari-browser open <url> [--new-tab] [--new-window] [--foreground]
safari-browser back / forward / reload / close
```

**What you are looking at stays** (#494). `open <url>` uses the tab that already
shows the page, or opens a new tab, and neither brings Safari or a window to the
front nor puts another tab in place of the one the front window shows:

- a new tab is made behind the current one, and a new window behind the front one;
- a page that another window has in a tab behind becomes the current tab of that
  window, which stays where it is; in the front window nothing is switched.

`open` and `tab new` print the flags that name the tab, `--window-id <id>
--tab-in-window <n>`, as the one line on stdout. `open` prints nothing there when
a flag of yours named the tab it goes to: use that flag again. With `--replace-tab` it prints nothing either: that is the
tab in front. Give them to the commands that
follow, as in the Quick Start, or name the tab with `--url`. A command that names no tab still acts on the
tab in front, which is then not the page that was opened. So for 30 minutes after
that, a command that would change a page (`click`, `fill`, `js`, `reload`, `close`,
`upload` and the like) and names no tab fails and says which flags to add, unless the tab in front is the one that
was opened last, and one
that only reads says on stderr which tab it reads. An `open` that went to a tab that you named with a flag starts no such 30 minutes. `--window 1` means the tab in
front all the same. The note that this needs is a file in your temporary folder with window
ids, tab numbers and times, and nothing about the pages.

The tab number is a position: when a tab to its left is closed or moved, it names
another tab. For a run in which that can happen, name the tab with `--url`.

`--foreground` shows the page: its tab becomes the current one, its window is
raised, and Safari comes to the front. An agent should ask the person first. With
it, a page that is open only in another macOS Space is left there, and gets a new
tab in the front window. When the front window is in another Space too, the page's
tab is made the current one where it is, in whichever window that is, and the
window is not raised. With several
displays, a window counts as being here when one of them shows it. When macOS does
not say in which Space a window is, the window is raised, and stderr says so.

With `--profile P` it does the same within P's windows; the page P shows now is
left alone. `--replace-tab`, or a flag that names a tab or a window, puts the
page in that tab instead. That fails when the window is known to have a dialog
open, because another page can take the dialog away: answer it first, or use
`--new-tab`.

When `open` navigates a tab that shows a PDF, it looks for 5 seconds (the last answer may take one more) whether the tab
really runs another document, and warns on stderr if it still runs the PDF: Safari can give the tab its new address and keep the old
document, and then `js` answers for the PDF. Going to another tab or window meanwhile changes nothing: it is the tab that was navigated that is looked at. It is known by its number, though, so when a tab opens or closes to its left, or it is moved, during those seconds, another tab is looked at. When its page began to load before the navigation, a note says that it could not be checked; when it began after it, nothing is said. The exit status does not change; `open --new-tab` avoids the case.
A PDF tab that runs no JavaScript at that moment is not checked, and neither is a jump to another place in the same
PDF (`#page=2`), unless the page cannot say that the address is one.

### Element Discovery (Snapshot + @ref)

```bash
safari-browser snapshot                # scan interactive elements → @e1, @e2...
safari-browser snapshot -c             # compact (exclude hidden)
safari-browser snapshot -d 3           # limit DOM depth
safari-browser snapshot -s "form"      # scope to selector
safari-browser snapshot --json         # JSON array output
safari-browser snapshot --page         # full page state (accessibility tree + metadata)
safari-browser snapshot --page --json  # full page state as JSON
safari-browser snapshot --page -s "main"  # scoped page scan
```

All selector-accepting commands support `@eN` refs.

### Element Interaction

```bash
safari-browser click <sel>             # click
safari-browser dblclick <sel>          # double-click
safari-browser fill <sel> <text>       # clear + fill (fires input/change events)
safari-browser type <sel> <text>       # append text
safari-browser select <sel> <value>    # dropdown
safari-browser hover <sel>             # hover
safari-browser focus <sel>             # focus
safari-browser check / uncheck <sel>   # checkbox
safari-browser scroll <dir> [px]       # up/down/left/right (default 500px)
safari-browser scroll <dir> [px] --selector <sel>   # scroll a nested container
safari-browser scrollintoview <sel>    # scroll into view
safari-browser drag <src> <dst>        # drag and drop
safari-browser highlight <sel>         # red outline (debug)
```

`--selector` scrolls a nested scrollable container (message lists, feeds)
rather than the page — `window.scrollBy` does nothing to those, and the page
around them often has nothing to scroll at all. The command reports the two
outcomes that would otherwise be silent no-ops: an element with no overflow
fails with `Element matches but is not scrollable` (usually the selector
matched a wrapper rather than the child carrying the overflow, so the error
includes a one-liner that lists the page's real scroll containers), and a
container already at the end of its range prints a `did not move` note to
stderr — not an error, but a loop that cannot see it never terminates.

### Keyboard

```bash
safari-browser press Enter
safari-browser press Tab / Escape
safari-browser press Control+a         # modifier combos
safari-browser press Shift+Tab
```

### Find Elements

```bash
safari-browser find text "Submit" click
safari-browser find role "button" click
safari-browser find label "Email" fill "user@example.com"
safari-browser find placeholder "Search" fill "query"
```

### Page & Element Info

```bash
safari-browser get url / title / source
safari-browser get text [selector]     # full page or element
safari-browser get html <sel>          # innerHTML
safari-browser get value <sel>         # input value
safari-browser get attr <sel> <name>   # attribute
safari-browser get count <sel>         # element count
safari-browser get box <sel>           # bounding box (JSON)
```

### State Checks

```bash
safari-browser is visible <sel>        # true/false
safari-browser is exists <sel>
safari-browser is enabled <sel>
safari-browser is checked <sel>
safari-browser is dialog               # true/false; unknown exits 2
safari-browser is dialog --json        # state, window_id, messages, reason
```

`is dialog` independently inspects the selected tab in Safari's main window using
Accessibility, so it does not wait behind a blocked JavaScript invocation. It
accepts no selector or target flags and does not activate Safari, change tabs,
or dismiss anything. Its AX observation has an 800 ms budget, separate from CLI
startup. `true` and `false` exit 0; `unknown` exits 2 with a reason on stderr.
JSON uses `present`, `clear`, or `unknown` and preserves the same exit behavior.

A clear result requires a complete observation of the same visible,
non-minimized window. Missing permissions, unavailable GUI, changed identity,
partial reads, or an empty observation with unconfirmed window visibility produce
`unknown`. A result is an observation, not a guarantee that a later click cannot
open a dialog or that every background tab is free of pending dialogs. Safari
need not be the foreground app. Any native blocking sheet/dialog in the
identified window counts as present; the result is not limited to JavaScript
alerts. Explicit
`is dialog` remains available when automatic entry probing is opted out.


### JavaScript

```bash
safari-browser js "<code>"             # execute JS, print result
safari-browser js --file script.js     # from file
safari-browser js --large "<code>"     # chunked read for large output (>1MB)
safari-browser js --output file "<code>"  # write result to file
```

`js` is eval-free (#76): it works on strict-CSP pages (`script-src` without
`'unsafe-eval'` — facebook.com, claude.ai, most modern sites). A single
expression prints its value (`js "1+1"` → `2`). A multi-statement script runs
as a function body — use `return` for a value:

```bash
safari-browser js "var a = 2; return a + 3;"   # → 5
```

Breaking change vs pre-#76: multi-statement scripts no longer yield the last
expression's value implicitly (old page-context `eval()` semantics); without
`return` the result is `undefined`. Code that itself calls `eval()`/`new
Function()` still fails on strict-CSP pages — the error includes a hint.

Two edge notes (#76 verify round):

- Grammatically ambiguous inputs now parse as expressions: `js "{}"` yields
  `[object Object]` (eval treated it as an empty block → `undefined`), and
  `js "function f(){}"` / `js "class A {}"` yield the source text instead of
  declaring anything.

**A `js` step of an `exec` script answers as the `js` command does** (#80,
#283): the two run the code in the same way, so it moves between them unchanged,
with its errors and with a large result. The options `--file`, `--large` and
`--output` make a step run as a process of its own.

| Snippet | `js`, and a `js` step |
|---|---|
| `1 + 1` | `2` |
| `document.title` | the title |
| `{}` | `[object Object]` |
| `var a = 2; a + 3` | `undefined` |
| `var a = 2; return a + 3` | `5` |

`#80` was filed expecting `exec` to keep completion-value semantics
(`var a = 2; a + 3` → `5`). It does not: code of several statements needs a
`return`.

### Screenshot, PDF & Upload

```bash
safari-browser screenshot [path]       # window screenshot (default: screenshot.png)
safari-browser screenshot --full path  # full page
safari-browser pdf --allow-hid [path]  # export as PDF; Safari comes to the front for a moment; refuses an existing destination
safari-browser pdf --allow-hid --overwrite page.pdf  # explicitly allow replacement
safari-browser upload <sel> <file>     # through JavaScript (default; up to 10 MB, needs no permission)
safari-browser upload --native <sel> <file>  # native file dialog, any size; brings Safari to the front and uses the clipboard
safari-browser upload --js "input[type=file]" file.pdf --frame "iframe[src*=picker]"  # a field inside a same-origin frame
```

`upload` puts the file into the page through JavaScript, whatever permissions it has, so it takes neither the front nor the keyboard (#494). That way ends at 10 MB. `--native` (or `--allow-hid`) uses Safari's file dialog for a file of any size: it needs the Accessibility permission, from macOS 27.3 on for the whole Mac, brings Safari to the front and uses the clipboard, so an agent should ask the person first. `--js` is still accepted and names the default; together with `--native` or `--allow-hid` it is an error.

`--frame <css>` (only with `--js`) looks the file input up inside a frame of the page, for a picker that keeps its field in an iframe. The frame must be of the page's own origin, and each selector must match exactly one element; anything else is an error that names what was found, before the file is sent. One level only: a frame inside a frame is not reached. The file is made by the frame's own constructors, and `input` and `change` are sent; a page that takes the file and empties the field is not a failure. A line on stderr says which file was given to the field; look at the page to see what it did with it. The 10 MB limit of `--js` holds.

`pdf` always requires `--allow-hid`, because Safari takes "Export as PDF…" only while it is in front (#102). It comes to the front for that one press, and then what was there comes back: 0.12 to 0.15 seconds in five exports on macOS 27.4. The panel that saves opens and is answered behind it. No key is pressed, the clipboard is not used, and the menu and the panel are found by identifiers, not by their titles. It needs the Accessibility permission, and the tab becomes the current one of its window. When the window shows a dialog, or another `pdf` or native upload of yours runs, the command stops before Safari moves. A window in a Space that is not shown cannot be read: when Safari has other windows on your desktop, macOS does not go to a full-screen one, and the export fails with nothing pressed. Let the command end by itself: one that is stopped with Ctrl-C can leave Safari in front, or its panel open. It needs Accessibility for the whole Mac (see "Whose permission counts").

`upload --native` presses no key (#101). It puts the URL of the file into the clipboard, clicks the file field, chooses Paste in Safari's Edit menu, and presses Open or Upload when the dialog stays open. Until the file is chosen, do not use Safari and do not copy anything.

- **The clipboard** gets back what was in it when the upload has ended, also when it failed or ran out of time. When something else was copied meanwhile, that stays, and stderr says so. Contents of more than 64 MiB, or that cannot be read, are not touched: the upload stops first. When it cannot be put back, stderr says so. A command that is killed or ended with Ctrl-C stops the upload where it is and leaves the file in the clipboard, and macOS has no way to exclude another program that writes at the same moment.
- **Safari has to come to the front.** macOS can refuse that, for example while it asks for a password. The upload says so after ten seconds, or ends with the timeout when that is shorter, and has clicked nothing.
- **One at a time.** A second native upload, or a `pdf`, of the same user stops at once, before it touches Safari.
- **The window and the page** that were found at the start stay the target: a window that moved in the order of the windows is still the one, and a page that changed stops the upload before the file field is clicked.
- **Before Open is pressed**, the command reads which file is selected in the dialog, in column, list and icon view. When it is another file, more than one, or cannot be read, nothing is pressed. The dialog needs a moment to go to the folder of the file, so the command looks again for up to three seconds before it gives up, and until the time is over while nothing is selected yet. It never pastes or presses twice.
- **Success** means that the page got a new `input` or `change` event with one file of that name, size and time. Before an error is reported, the page is asked for about a second more, so a file that arrived is a success also when you went to another application meanwhile. A page may empty or replace the field afterwards. When the dialog is cancelled, or the field holds that file already, the command fails at once and says so. When the page went to another address as soon as it got the file, the command cannot tell: it fails and says to look at the page before another try. A script of the page that ran earlier can change what the field shows, so this is no proof of the bytes that the page received.
- **One regular file**, not a folder: a field with `webkitdirectory` is refused. The path is followed as the file system follows it, symbolic links and a `..` behind one included.
- **Language.** The menu and the buttons are known in English and Traditional Chinese. With Safari in another language the upload stops and says what it did not find.

It was tried on a real Safari on 2026-12-31 (macOS 27.4): with the dialog in the column, list and icon view, with a cancelled dialog, a timeout and a file of 20 MB. Three of the uploads stopped before the file was chosen and pressed nothing: two because the clipboard changed meanwhile, and of the third the message was not kept. On 2027-01-01, with the questions to System Events gone, more than 50 uploads were tried, these cases among them: every file arrived, in 4.2 to 10.6 seconds each on a busy Mac. In eight runs of each, in turn, the median was 5.3 seconds, and 6.2 seconds for the way with key presses that this one replaced. Files below a folder with very many entries ran out of time (see `--timeout`). What was measured before is in [`docs/operation-paths.md`](docs/operation-paths.md) and [the readiness report](docs/native-readiness.md).

`pdf --overwrite` is a separate opt-in for replacing a destination and still requires `--allow-hid`. Without it, an existing effective path is rejected before GUI interaction; a path created later is preserved by an atomic no-replace operation. A path without an extension receives `.pdf`; an explicit extension (including `.txt`) is kept. A successful command prints the actual published path with terminal control characters escaped.

Safari saves the file under a name that no other file has, such as `safari-browser-3F2504E0….pdf`, in the folder that was used last in it. The command finds it there, moves it to a private folder, and validates a coherent, readable PDF with at least one page before atomically publishing an independent snapshot. If the folder of Safari is synced to a cloud service, the file can be there for a moment. Old output or a press of Save cannot establish success. All of it shares a 60-second budget; this is not a hard real-time guarantee for a stalled filesystem syscall. Save is pressed once, and no uncertain publication is replayed. When a step fails, the panel is cancelled, or the error says that it may still be open.

With `--overwrite`, publication replaces the destination directory entry. A leaf symlink to a regular file or a missing target is replaced without writing through to its target; directories, links to directories, and special files are refused. Existing regular-file permissions are retained, and a new file receives the staging PDF's permissions. Temporary content stays in private directories and is cleaned up on normal success, failure, or cancellation.

Native upload and PDF export may confirm the initial Open/Save sheet for the path you supplied. For an upload that needs a unique enabled button named `Open`, `Upload`, `打開`, `開啟` or `上傳`, with frontmost and sheet checks; missing, ambiguous, disabled, or unsupported-language buttons cause refusal, and no key is pressed. If its file chooser remains open after refusal, cancel it in Safari before retrying. The warning appears before Safari moves. What the script of an upload records is returned afterwards as a terminal-escaped, bounded `file dialog trace:` on stderr, including on failure or timeout; it records attempted actions and does not prove that the upload succeeded.

Which commands synthesise keyboard/mouse events, which reach Safari another way, and the rule for when a keystroke path may be deleted: [`docs/operation-paths.md`](docs/operation-paths.md). No command presses a key any more; `--allow-hid` on `pdf` is the consent to come to the front.

### Tab Management

```bash
safari-browser tabs [--json]           # list all tabs of the window (with several: name one)
safari-browser tabs --window 2         # list tabs of window 2
safari-browser tab <n>                 # switch to tab; Safari and the window stay where they are
safari-browser tab new                 # new tab behind the current one; prints the flags that name it
safari-browser tab new --window 2      # new tab in window 2
safari-browser tab new --window-id <id> # new tab in that window (#352)
safari-browser tab new --foreground    # and show it: ask the person first
```

### Blocking Dialogs

A pending alert or confirm on a background tab may freeze its JavaScript while
remaining absent from Safari’s visible dialog tree. After a process timeout or
an empty `get text` result, fixed-tab targets get a bounded, read-only activity
check. If the resolved tab is still in the background, stderr explains that a
pending dialog may be hidden; after a timeout it also says that Safari may have
suspended the tab, and what to try before following the error's Console.app hint. These are diagnostic possibilities, not proof; an empty text that the page answered is a success as before (no answer is an error), and timeouts keep
their original error. Unknown/stale observations produce no background claim.

A dialog in one Safari window can also keep the pages of all the others from
answering. After a timeout of a command that runs JavaScript in a tab, reads its text or navigates it with `open`, or of a whole `exec` script that
the daemon runs (not of `get source`, `get title` or a list of the tabs), and when Accessibility is granted and the probe is
not switched off, and the screen is not locked and shows your own session, stderr names each window in which it saw a dialog, by its id only, and says when not every window could be read: `safari-browser dialog list --window-id <id>` shows what it says (#489).

Recheck the target, run `safari-browser tab focus` with the same target flags
(it changes the tab that the window shows, so an agent asks the person first)
and inspect `safari-browser dialog list`. These steps are not performed
automatically, and a timed-out action must not be replayed merely because the
target was in the background. Normal non-empty results add no activity query.
The diagnostic uses a direct osascript call with a 0.3-second timeout plus the
existing maximum one-second termination grace, without requiring AX permission.

`dialog list` waits up to 800 ms for a complete inspection of all windows. Unresponsive windows, failed reads or traversal limits produce a nonzero incomplete-inspection error, never a successful “no dialog” answer. `--window` and `--profile` first ask Safari for its windows, which has the time limit of any other script (30 s); when Safari does not answer that, use `--window-id` without `--profile`, which asks it nothing. Entry and global probes share one worker; retry after an in-flight inspection finishes. Dismissal re-reads synchronously and refuses an incomplete or expired observation before pressing a button.

When the inspection is incomplete, `dialog list` looks once more, for up to 800 ms, with a share of the time for each window. It prints the dialogs that it saw and the window of each, says that there may be one and that the inspection is incomplete, and still ends with an error. The error names the windows that could not be read whole; `--window-id` looks at one of them only. Without a scope, the text of several dialogs, or of a window that may be a page, is not shown. Nothing can be pressed until an inspection is complete.

The panels that choose a file, save one or print are drawn by macOS and not by Safari. `dialog list` shows their text and buttons, and leaves out your folders and files. What is selected, the name, the folder and the printer are not read, so `dialog dismiss` presses only the button that cancels them; press "Upload", "Save" or "Print" yourself. `dialog list --printer` also shows the printer, whose name can have an address of your network in it. Sometimes nothing in such a sheet can be read: `dialog list` then says that it may be the panel that saves a file. With Accessibility for Safari alone, one that chooses or saves a file is reported as a dialog that could not be read, and cannot be cancelled.

`dialog save-pdf <path>` is for a page that opens the panel that prints by itself: it saves the page through the "PDF" menu of that panel and prints nothing. It uses no key, and Safari stays where it is. The panel first saves the file as `safari-browser-<UUID>.pdf` in the folder that was used last in Safari, and the command moves it to `<path>` (when a second file of that name is there, or it was changed meanwhile, it is copied, and standard error names what stays); when that folder is synced to a cloud service, the file can be there for a moment. Like any PDF that macOS makes, it can name the owner of the Mac as its author. When a step does not work, the error names it, and the panel is put back as it was or the error says what may still be open. It was measured on macOS 27.4. To keep a PDF that a tab shows, use `save-pdf`.

Dialog messages include Safari’s read-only alert body as well as its source heading. Editable prompt fields are excluded; unreadable or incomplete AX details can still limit the message. Text output escapes control characters and marks truncation.

```bash
safari-browser dialog list                     # show the dialog's text and buttons
safari-browser dialog dismiss --button "取消"   # press the button you named
safari-browser dialog dismiss --cancel         # press the button that cancels the dialog
safari-browser dialog list --window-id 2838    # look at one window only
safari-browser dialog save-pdf report.pdf      # save a page that printed itself, and print nothing
safari-browser dialog dismiss --window-id 2838 --button "取消"
safari-browser dialog list --profile Work      # look at the windows of one profile only
```

`--cancel` presses the button that the dialog names as cancelling it, also when
it shows no buttons, and in a panel that chooses or saves a file the one that
macOS marks as such. When there is none, nothing is pressed. Cancelling can use up a download that a site offers only once, so a
script asks the person first. There is no option that presses the default button.

`--window-id` takes Safari's stable window ID, which the warning below and
`blocking_dialog.window_id` of `documents --json` give, not the index of
`--window`. Only that window is inspected, so another window that does not
answer, or that has a dialog of its own, no longer stops the command. The IDs
of all windows are still read. When the window cannot be read, all windows are
looked at once more, for up to 800 ms, only to name a window that is a dialog itself (below).

`--profile P` looks at the windows of that profile only, and `--window N` at the
N-th window from the front, with `--profile` of that profile. Both are turned
into window IDs once, when the command starts. A profile without a window, or a
window that is not there, is an error and not "no dialog". When one of the
windows cannot be looked at whole, the inspection is incomplete. There is no
`--url`: Safari exposes the dialog of the tab that a window shows, so `--url`
could name one tab and find the dialog of another.

While a page asks whether to leave it, Safari shows the question as a window of
its own, and the window of the page cannot be read. The inspection of that
window then fails and names the other one by its ID, with the command that reads
it. Safari does not list it for any profile, so with a preferred profile that
command begins with `SAFARI_BROWSER_PROFILE=`, and `dialog dismiss` has to as well.
A tool call to `safari-browser mcp` cannot say that for one call: with a preferred
profile, answer such a question in a terminal, or start the server without one.

When several dialogs are found, their text is shown only if you said where to
look, with one of these options or with `--expect-window-id`: without them they
can belong to windows of any profile.

For an automated handoff, supply `--expect-window-id` and `--expect-message`
together when dismissing. The ID is Safari’s stable window ID, not the index
used by `--window`; the message is the exact raw text, not a truncated or
escaped display string. The command rejects an initial message mismatch and
checks the expected window on the fresh snapshot used to press the named
button. Like `--window-id`, `--expect-window-id` confines the inspection to that
window. Its existing message/button fingerprint check still applies. Omit both
flags to keep the ordinary named-button workflow.

Commands that resolve a target document or native window check that window
for a blocking dialog before acting. This includes `get`, `js`, `click`,
`fill`, `snapshot`, `close`, `pdf`, `tab focus`, `upload`, `save-image`,
`screenshot`, and explicit `tabs --window`. A confirmed dialog is announced
on stderr; stdout keeps its normal format:

```
⚠ BLOCKING DIALOG in window id 2838: "Failed to add criteria, not all criteria has been entered." — buttons: "關閉". Run: safari-browser dialog list --window-id 2838
```

Read-only AppleScript commands (`get title`, `get url`) still succeed — the
line is on stderr and stdout is untouched, so pipelines keep working. Anything
that has to run JavaScript in that tab (`js`, `click`, `fill`, …) fails at once
with a non-zero exit instead of waiting for the 30-second osascript timeout;
`get text` runs its AppleScript first and fails only if that came back empty.

### Hidden pages

Safari does not draw a page whose tab is in the background, whose window is
covered completely, or whose display sleeps: `document.visibilityState` is
`hidden`. A site that loads its content as it draws then stops, and a read gives
an old or empty page. `js`, `snapshot`, `wait --js` and the `get` commands that
read the page (`text`, `source`, `html`, `value`, `attr`, `count`, `box`) say so
once on stderr; stdout and the exit status stay as they are. Nothing is said when the
state cannot be tied to the page that was read. For a read of a text that is when the
address changed meanwhile (also by the code of `js`), when the page has none, or when the
read took more than 8 seconds; for a number (`get count`, a `get value` that is one), when
another page is at that place. `wait --js` reads the state with its condition.
When a `wait` times out
on a hidden page its error names that too. `documents --json` has `visibility`
(`visible`, `hidden`, `unknown`) on every row, and with a targeting flag the text
listing marks the rows `[hidden]`. The current tab of a window is asked only when the
window is known to be free of a dialog, which takes the Accessibility permission and a
session that is not locked; without them it is `unknown`. Of the steps of
`exec` that a daemon runs itself, only `js` gives the warning.

For a long run on a site that needs drawing, give it a window of its own that
stays uncovered (`open --new-window --foreground`, which brings it to the front; with profiles
`open --new-window --profile P --allow-hid`, since Safari picks the profile otherwise), and keep the display awake with
`caffeinate -u -t <seconds>`; `caffeinate -d` keeps it from going to sleep but
does not wake it. Waking a display changes what the person at the Mac sees, so a
script asks first; safari-browser does neither by itself. A page that `open` made in
the background (#494) is hidden as well. While a page is hidden,
wait and try again rather than count its items as failed.

### Dialogs in listings

`documents` and `tabs` annotate listing rows with a visible native-dialog
snapshot, as described below. Exec relays diagnostics in both subprocess and
daemon modes. A `--tab` deprecation notice or `--first-match` summary can precede the
dialog warning. `2>&1 | tail -1` still selects the last output line; use
`set -o pipefail` or inspect the upstream command status to preserve failures.

The native Accessibility walk uses a stable window ID, never AX array order.
It stops at the WebArea boundary, so a page's ARIA dialog does not count as a
native dialog that suspends JavaScript, and at the group in which Safari shows a PDF. Failed reads, missing identity,
truncated native UI branches, or a busy/timed-out worker produce `unprobed`
and a warning, not a claim that no dialog exists.

The entry probe (the check each command makes) never takes its target window
itself for the dialog, and it does not look inside the toolbar, the tab bar or
a tab (#328): on Safari 27.2 a JavaScript dialog appears in the tab content and
a sheet on the window, so a Safari control there is not reported as a blocking
dialog. `dialog list`, `dialog dismiss`, `is dialog` and the dialog state in
`documents` / `tabs` still inspect the whole window, window root included
(#326); only a browser window itself, which has a toolbar or a tab bar directly
under it, that toolbar (#333) and the Caps Lock indicator that macOS shows at the
address field (#604) are not taken for a dialog. When Safari does
not answer in time which of the two a window is, the answer says that it is
incomplete, and `dialog dismiss` presses nothing; a toolbar and a tab bar directly
under that window are not looked at, and with a sheet in it `dialog dismiss` says
that there are two dialogs. With `SAFARI_BROWSER_DIALOG_PROBE_DEBUG=1` the debug line also names
where a found dialog sits, as a role path (`present at AXWindow/… > …`, roles
only, never text).

When a page begins a download and its site has not been allowed to download yet, Safari asks in the tab (#240).
`dialog list` shows the question, and commands that run JavaScript in that tab stop until it is answered. Do not click again on
the page: the download waits for the answer. To allow it changes a setting of Safari for the site, so let the
person decide; to cancel it stores nothing. The question is seen only while its tab is the current tab of the
window. In another tab nothing shows that a download waits.

When the GUI session is locked or unavailable, `dialog list`, `dialog dismiss`,
and screenshots report that session problem before attempting AX operations.
Unlock the Mac or run from an active logged-in GUI session, then retry; a locked
session is not evidence that no dialog or Safari window exists. Entry probes
remain `unprobed` in that state (#144). A session reported as off-console or not
fully logged in is also unavailable, including a background user after fast user
switching. Remote shells must have an available GUI session; SSH-specific behavior
has not been verified.

Probes share a **200 ms total budget per logical command**, following #126's
final budget decision. Each worker wait is limited to less than 100 ms; an
unfinished worker prevents new work from being queued. A daemon exec step is
one logical command, matching its subprocess counterpart. Window-ID resolution
uses the normal AppleScript transport and is separate from this AX budget.
Within a command, cached verdicts require the same key and a fresh monotonic
TTL; another window's dialog is never used to classify the target's failure. A
`js` subcommand invocation additionally permits at most one actual probe across target
resolution and all protocol steps, including timeout diagnostics. Cache expiry,
a changed window or forced refresh after that allowance is spent returns
`unprobed`; it never extends an old clear/blocked verdict. A timeout retains its
original error when no fresh evidence remains. One look at all windows after a
timeout (#489), of at most 800 ms, is outside this allowance and the 200 ms. Other commands retain their
existing refresh behavior. A `js` step that the daemon runs in-process for `exec`
has the same allowance, one per step: each step is a logical command with its
own allowance, so one step's probe does not use up the next step's. The other
in-process `exec` steps retain their existing refresh behavior.
Checks skipped because the single-probe allowance was spent do not add an
incomplete-inspection warning; debug mode labels them `skipped: invocation limit`.
The underlying state remains `unprobed`. Time-budget exhaustion and genuinely
incomplete probes retain their existing warning behavior.
`SAFARI_BROWSER_DIALOG_PROBE_DEBUG=1` prints per-probe costs; the e2e harness
asserts their per-command sum stays within 200 ms.

`SAFARI_BROWSER_NO_DIALOG_PROBE=1` (exactly `1`) switches all of this off —
the warning, the fast-fail, and the "probe unavailable" notice — for scripts
that accept going back to the pre-#126 behaviour; `SAFARI_BROWSER_DIALOG_PROBE_DEBUG=1`
prints the probe's cost and verdict. A dialog that opens during an operation
cannot be predicted by the entry probe. Target-aware timeout paths recheck
that window when both probe time and invocation allowance remain, and when it has no dialog, look at all
windows once (#489). A dialog that is seen in the window of the target replaces the timeout as the error. The
timeout stays, and a line names that dialog, when a daemon ran the command, for the navigation of `open`, and for the
worker of `upload --native`, whose click opens a dialog itself. For `js`, whose one check of that window was before the code
ran, the timeout stays too, and the line names the window alone. A dialog in another window never replaces the error. Safari only renders a dialog in a window's
*active* tab: an alert pending in a background tab freezes that tab's JavaScript
without any dialog to find — `tab focus` the tab first (#131). Without the Accessibility grant the probe cannot run, and it
says so once rather than staying quiet — no permission means no information,
not "no dialog". (#126)

A JavaScript `alert` / `confirm` blocks `js`, `get text` and anything else that
runs script in that document, and `dialog list` is often the fastest way to find
out why a command hung. It sees only the windows of the Spaces that are shown
now: a window on another desktop, or one in full screen behind the desktop, is
not looked at, also when no dialog was found. Show that Space first (#568).

Dismissal deliberately makes you name the button, or say `--cancel` for the one
that cancels it, and there is no
press-the-default shortcut: clicking an unread dialog can confirm an action you
never saw. The dialog's full text is printed before the press so your log records
what was dismissed. A title that matches nothing presses nothing and lists the
real buttons instead — they are localized.

Dialog text escapes control characters and internal quotes. Each message and the
complete button list is limited to 256 Unicode scalars with explicit `[truncated]`
markers. Matching still uses original button titles; display escapes are not part
of a title. Inspect the dialog in Safari when the displayed text is incomplete.

If the page swaps the dialog out between `list` and `dismiss`, the press is
refused rather than aimed at whatever is there now, and the new dialog's text is
printed so you can decide against it. Same reason: a button you named on one
dialog is not consent for the button in that position on another.

The press uses the Accessibility action, not synthetic input, so the cursor never
moves and `--allow-hid` is neither needed nor accepted. It does need the
Accessibility grant (see below), and it does change state, which is why it is a
command you type rather than something that happens automatically.

### Local Safari Data (#109)

Four read-only commands that query Safari's on-disk data rather than the
running browser. They answer "what did I look at before" — the one question no
other command in this tool can, since everything else only sees what is
currently open. Safari does not need to be running.

```bash
safari-browser history --search "agent" --since 2026-01-01   # visited pages
safari-browser bookmarks --folder AI --search "swift"        # bookmarks + Reading List
safari-browser cloud-tabs                                    # tabs open on your other devices
safari-browser downloads --limit 20                          # download history
```

All four take `--json`. Explanatory text goes to stderr and data rows to stdout.
Text fields escape terminal controls, quotes, backslashes and embedded column
separators; JSON preserves the original values. Use JSON for lossless processing.
`bookmarks --search` matches title or URL case-insensitively and combines with
`--folder` as an intersection.

SQLite sources are opened read-only and backed up into memory using SQLite's
[Backup API](https://sqlite.org/backup.html); plist bytes are read directly into
memory. The commands create no new disk copies of browser data, so interruption
cannot leave a new `safari-data-*` copy behind. SQLite participates in normal read
locking and WAL index maintenance, while source database content stays read-only.
The read transaction ends before parsing/querying the private snapshot. Busy
retries have a five-second budget; filesystem calls themselves remain OS-managed.
This replaces the old independent main/WAL/SHM copy strategy (#111–#113).
If macOS SQLite cannot open a checkpointed WAL database with absent sidecars,
a local APFS/HFS fallback holds an exclusive SQLite-compatible OFD lease before
reading the held descriptor as immutable. The lease requires a read/write file
descriptor solely for locking; no source content or sidecar is written. A nonempty
WAL, unsupported filesystem, or unavailable lease fails explicitly. Only the first
source open can report normal absence; missing auxiliary files cannot produce an
empty success. The lease protects against cooperating POSIX SQLite writers, not
arbitrary raw file modifications.

Missing files are normal absence; source EACCES/EPERM means permission denial;
other I/O errors are reported as I/O errors, with the original source path.
Malformed required fields fail when no examined record is usable. Partial failures
produce stderr counts and locations while retaining valid rows. Missing or
unrepresentable optional dates/counts appear as JSON `null`, not invented facts.
History stops stepping as soon as it has enough accepted matches. SQLite may still
need an internal scan/sort before yielding rows if no suitable index exists (#117).

`history` and `downloads` default to **50 rows** (override with `--limit`)
because they expose a long-term record of behavior; `bookmarks` and
`cloud-tabs` have no limit because they show curated or currently-open state.

A source file that does not exist is not an error — `cloud-tabs` on a Mac that
never enabled iCloud tab syncing exits 0 with an empty result and a note on
stderr. These commands require **Full Disk Access**, which `setup` does not
handle; see below.

### Settings of Safari (#303, #388)

Some settings of Safari decide what automation gets: where a download goes, and what a site may do. They can be read.

```bash
safari-browser settings show                          # where downloads go: a folder, or a panel each time
safari-browser settings show --host www.example.org   # and what Safari stores for that site
```

- Nothing is changed. Most of what Safari stores for a site is synchronised to your other devices.
- A value is explained only where it was measured, on macOS 27.4: `0` of `downloads` lets the site download. The others
  are shown as Safari stores them, with "meaning not known".
- A site without a stored value follows the general setting of Safari, which is not shown.
- A site is stored under its host, and `example.org` and `www.example.org` are two. There is no list of all sites: it
  would say where you have been.
- When the download location is not stored as expected, or the folder is gone, the answer is "unknown" with the reason.
  "Safari asks each time" goes by the name of the stored key: a download with that setting was not tried.
- `--json` has the same. What is stored for a site needs **Full Disk Access**; the download location does not.

### Cached PDFs (#210)

Publishers can treat a script-issued `fetch()` from the page as automated
traffic. Safari does not need one to show a PDF: WebKit's network cache already
holds the response body. `pdf-cache` reads that copy, so **no request leaves the
machine and nothing in Safari is driven** — it only reads files (and, when you
give a tab flag, asks Safari for that tab's URL).

```bash
safari-browser pdf-cache list                                   # PDFs in the cache (URL shown without query)
safari-browser pdf-cache get paper.pdf --url example.org/a.pdf  # the tab whose URL matches
safari-browser pdf-cache get paper.pdf --key 9F3A62C1           # a key (8+ hex chars) from `list`
safari-browser pdf-cache list --source webkit-pdfs              # the WebKitPDFs-* temporaries
safari-browser pdf-cache get paper.pdf --source webkit-pdfs --file paper.pdf
safari-browser pdf-cache get paper.pdf --source webkit-pdfs --file WebKitPDFs-AB12/paper.pdf  # same name in two folders
```

A listing row is not tied to any tab, and the URL it shows has no query, so the same URL there can be a different PDF: `--key` and `--file` are for a PDF a person has identified. URLs are shown without query, fragment, credentials or path parameters, in `--json` too, and to their end, where the file name is. File names are shown with odd characters escaped; `list --source webkit-pdfs --json` gives them as they are.

`get` acts only on an explicit selection — one of a tab flag, `--key`, or
`--source webkit-pdfs --file` — and never picks a PDF for you, not even when only
one is cached. A tab is matched by its **exact URL** (fragment removed); a URL
with no cached record stops and says so (and says how many PDFs in the cache it could
not read, because the one you mean may be among them); one cached in several
partitions stops and lists the candidates rather than guessing. The copy is written
`0600` with no ACL entries, only after it opens as a PDF whose pages can all be found
in its page tree (content streams and images are not decoded), and is renamed into
place, so a truncated file never appears under your name. An existing destination is
kept unless `--force`. A destination **inside Safari's own cache folder** is refused,
with or without `--force`. The destination is resolved the way `cp` resolves it
(`link/../x.pdf` follows the link; a quoted `~` is a folder named `~`).

Only the **default profile's** network cache is read: a named profile keeps its own
store, so `pdf-cache get` refuses `--profile`, and a tab under a preferred profile. These are the
only ways the command is told about a profile: without them, a tab chosen with `--url` or `--window` can still be a tab of a
named profile, whose URL is then looked up in the default profile's cache. When the name
of the tab's window begins as a named profile's does, the command warns on stderr and goes
on: that name is no proof, because a page title can look the same (#243).

URLs this command prints are shown without their query and fragment, because the
query of a signed URL can be a credential. (When a tab flag matches no tab, the
shared targeting error lists open tabs' URLs without query, fragment or credentials
too, as it does for every command; see #227.) `list` defaults to 50 rows (`--limit`).

The record layout is WebKit's private format; only `Version 17` and `Version 18` are
understood (Safari on macOS 27.3 and 27.4 writes the second, #375), and anything else
fails with what was seen instead of reporting an empty cache. For a PDF a tab is showing,
`save-pdf` with that tab's flag works without the cache. Each
record must name itself (an embedded hash equal to its file name) and must describe
the body file beside it (its recorded body length equals the file's size; one that does
not means Safari was writing or replacing it, and it is left out and counted); a record
for a byte range — part of a resource — is never listed. A store Safari has never
written to (an empty `Blobs` folder and `salt`) is an empty cache.
Responses small enough to be stored inside the record itself (no `-blob` file)
are not covered.

What is in the cache, tried on macOS 27.4 with PDFs of 60 KB, except where the table says less, from a server on the same Mac (#245):

| The PDF came with | In the cache within 5 s | `save-pdf` from the tab |
|---|---|---|
| `Cache-Control: max-age=3600`, `no-cache`, or no such header | yes, equal in each byte | yes |
| `Cache-Control: no-store` | no | yes |
| `max-age=3600`, and less than 1 KB | no (inside its record) | yes |
| `max-age=3600`, in a private window | no | yes |

Each was one request to the server. A PDF stays when its tab has left it. WebKit decides how long: on the Mac that
was looked at, about half of the records of every kind were older than 3.9 days, and the oldest had 57 days.

The `WebKitPDFs-*` folders were seen to appear after someone pressed
"Open with Preview" in Safari's PDF viewer (one observation), so that source is opt-in
and the command never presses it for you. Requires **Full Disk Access**, like the
local-data commands above.

### Saving what a tab displays (#338)

A response marked `Cache-Control: no-store` never reaches the disk cache `pdf-cache` reads, so a tab can
show a PDF that `pdf-cache get` cannot find (ScienceDirect's signed `main.pdf` URLs behave this way, probably
for this reason; their headers were not read). WebKit still holds the displayed document in memory, and `save-pdf` reads it from there:

```bash
safari-browser save-pdf paper.pdf --url 'example.org/main.pdf'
safari-browser save-pdf paper.pdf --window 2 --tab-in-window 3 --json   # path, size, pages, source, url, service_worker
```

- **No request for the document of its own** (a service worker can answer the read only when you pass `--allow-service-worker`, or when a same-origin script hides it from the check below). The only network API it uses is `fetch(location.href, {cache: 'only-if-cached'})`, which
  answers from what Safari holds or fails; there is no second attempt. Measured on Safari 27.2 against a local
  server that logs requests (`make test-save-pdf`, which opens a window; it runs only when that window is in the
  profile `E2E_SAVE_PDF_PROFILE` names, default 個人, and `E2E_SAVE_PDF_PROFILE=-` runs the rest in the front window's
  profile, skips the service-worker cases and exits 77).
  One thing is out of its hands: a response whose Content-Security-Policy blocks `connect-src` and names a
  report endpoint makes the browser post a violation report, with the full address, when the fetch is blocked.
  The page cannot see that policy beforehand.
- **A tab a service worker controls is read only with `--allow-service-worker`** (#390). A service worker can see
  the fetches of the page it controls and answer them from the network, so without the flag such a tab is refused
  before the fetch: nothing is read and neither the site nor the service worker sees anything. With the flag the
  same read is sent and checked afterwards, from the read's resource timing entry, whose `workerStart` is above 0
  when a service worker handled it, and the PDF is saved whatever the verdict. While WebKit holds the document a PDF
  document fetching its own URL is not handed to the service worker: on Safari 27.3 against a local server and
  three service workers, and in an off-screen WebKit view, the bytes matched what the server sent and neither the
  server nor the service worker saw the read (`not-seen`). When WebKit no longer holds it (it was dropped, or the
  page changed its address), the read goes to the service worker like any fetch, and the service worker can answer
  it from the network: the site may see that read; a file written then is the service worker's answer, which can
  differ from what the tab displayed, and the verdict is usually `seen` (`unconfirmed` when the read's timing entry is
  missing); an answer that is not 200 or not a PDF is not saved. How long WebKit keeps a displayed PDF
  has not been measured. The output names the verdict: `--json` always has `service_worker` (`none`, `not-seen`,
  `seen` or `unconfirmed`), the text line only when a service worker controls the tab. The verdict is an
  observation of the resource timing entries for that address, so another fetch of the same address made during the
  read counts too. The verdict, and the check whether a service worker controls the tab, come from the tab's own
  JavaScript: a service worker cannot change them, a script of the same origin that tampers with the tab can (it can
  make a controlled tab look uncontrolled: the read is then sent without the flag, and when WebKit does not hold the
  document it still goes to the service worker that controls the tab). A tab no service
  worker controls is read exactly as before, with or without the flag. The MCP tool `safari.save-pdf` has the same
  `allow-service-worker` option, so an MCP client can choose to read such a tab and accept the same cost (#390,
  decided 2026-12-04).
- **What it saves is what the fetch answers**, and that answer is made for the displayed PDF, except for a read made
  with `--allow-service-worker` that the service worker handled (usually verdict `seen`). Measured on Safari: a PDF
  served with a 404 is saved like any other, a tab reached through a redirect saves, and two tabs on one URL with different
  content each gave their own. In an off-screen WebKit view (`make test-save-pdf-webkit`, no Safari involved) the status reads 200 whatever the server sent. So, without the
  flag or while WebKit holds the document, it saves what the tab holds, and a server that sent only part of a document gives you that part: most such files fail the
  page check below, but a PDF with incremental updates cut at an earlier revision reads fine with fewer pages,
  and exits 0. Compare the page count if that matters.
- **It does run JavaScript in the tab**, which `pdf-cache` never does. It moves no mouse or keyboard, switches
  no tab, takes no focus, works on a background tab, and needs neither Accessibility nor Full Disk Access. It
  reads nothing from Safari's own folders. A destination inside Safari's cache folder is refused.
- **Name the tab.** There is no default front tab. The tab must display the PDF itself: a PDF embedded in an HTML
  page (`<embed>`, `<iframe>`, PDF.js) is refused with the document's content type.
- **When it fails**, WebKit no longer holds the document or the page's policy blocked the read; the page cannot
  tell which. No request for the document was sent, unless you passed `--allow-service-worker` and a service worker
  controls the tab, or a same-origin script hid the service worker from the check (see above). For a read made with
  the flag on a tab the page found controlled, the message (and the over-the-limit one, and the one for a copy that
  starts with `%PDF-` but is not readable) names the read's verdict and
  what the timing entries for the address show; on a tab the page found uncontrolled it names no service worker, and
  when that record cannot be read back it says the read may have gone to a service worker. The record, like the
  verdict, comes from the page. The openings of these messages are those of v2.9.0, except that bytes the service
  worker may have answered are called what the read returned. Display
  the PDF again, or save it by hand. A tab still
  loading runs no scripts, and the command says that instead. How long WebKit keeps the
  document is not known: a ScienceDirect tab still answered after 8 minutes, longer was not measured.
- Up to 256 MiB; 50 MB took about 30 s on Safari, moved in chunks. The file goes through the same checks as `pdf-cache get` (`%PDF-`, readable pages, an existing
  destination kept unless `--force`). The scripts it writes contain no address, and only the protocol, host and
  path come back, printed without path parameters, so a signed query does not reach its output or errors. Finding
  the tab is separate: `--url` reads the tabs' URLs as every command does, and with a live daemon its log keeps the
  start of those replies, with the addresses shortened to scheme, host and path (#230). Prefer `--url` with part of the path: `--url-exact` needs the whole
  address, query included, and the target check added to each step then carries it.

### Permissions

```bash
safari-browser setup                  # show status, then request what is missing
safari-browser setup --check          # both states (below), signature and what started this run; never raises a dialog (exit 1 if incomplete)
safari-browser setup --open-settings  # also open the relevant System Settings panes
```

**Whose permission counts** (#400): macOS looks at the app that a run was started from. When that
app has no Accessibility, as in a background session of an agent, a run uses what was given to
`safari-browser` itself. Run `setup --open-settings` once in a terminal, answer its dialogs, and give
by hand what macOS has no dialog for: Full Disk Access, and Accessibility from macOS 27.3 on (below).
Runs from everywhere on this Mac can use that from then on. The app's own permissions stay in use when it has Accessibility, and when
`safari-browser` itself lacks Accessibility, Automation of Safari, Full Disk Access, or Screen
Recording that the app has. Full Disk Access is part of it because a file in Documents or
Downloads would otherwise raise a dialog in the middle of a run.

**What you give away with it:** every program on this Mac that can start `safari-browser` can then
do what its commands do: run JavaScript in pages where you are signed in, read cookies, take
screenshots, and read the history. Do it only with a build that is signed with a Developer ID
(`make install-signed`): another program can load code of its own into an ad hoc build.
That `safari-browser` may control Safari is noted in `~/.config/safari-browser/may-control-safari`,
because macOS tells it only while Safari runs.
`SAFARI_BROWSER_OWN_GRANT=off` keeps a run to the permissions of what started it. It is a
setting for that run, and no protection: to take the permissions back, switch `safari-browser`
off in System Settings.

**Accessibility from macOS 27.3 on:** the request raises no dialog, but it puts `safari-browser` in a
menu of System Settings. Seen on 27.4, in Traditional Chinese (the English names are translated here):

1. Privacy & Security > 覆蓋系統與 App 防護: press "+", and choose `safari-browser` under "Recently Requested" (最近要求).
2. Press "Choose Apps" (選擇 App), then "+", and add Safari.
3. Confirm with Touch ID or your password, and press Done. `setup --check` shows the result.

Safari alone covers Safari's own windows, and with them pages, screenshots, and the dialogs of a page. The
dialogs that choose or save a file are not Safari's own. They need the other button of step 2, 覆蓋系統防護, which
lets `safari-browser` control the whole Mac. Without it, `upload --native`, `pdf` and `dialog save-pdf` do nothing
and say so, and `dialog list` and `dialog dismiss` cannot read such a dialog when a page has opened one. `upload`
without `--native` takes files up to 10 MB. Whether `open --new-window --allow-hid` with a profile works with
Safari alone was not tried.

These macOS permissions gate the CLI:

| Permission | Needed for | Without it | Handled by `setup`? |
|---|---|---|---|
| **Accessibility** (on macOS 27 shown as 覆蓋系統與 App 防護 in Traditional Chinese) | window resolution for `screenshot` / `pdf` / `upload --native`, blocked-dialog detection | those paths refuse; front-window resolution falls back to a heuristic and says so | yes; from macOS 27.3 on it names the steps, and you give it by hand |
| **Screen Recording** | the pixel capture inside `screenshot` | `screenshot` refuses with guidance | yes |
| **Automation** of Safari, and of System Events for `upload --native` and `open --new-window --allow-hid` with a profile | every command that asks Safari for something | those commands fail | yes |
| **Full Disk Access** | reading `~/Library/Safari/` for `history` / `bookmarks` / `cloud-tabs` / `downloads` / `settings show --host`, and Safari's cache folders for `pdf-cache` | those commands refuse with guidance specific to how this binary is signed | **no** — see below |

**`setup` shows Full Disk Access but does not ask for it** (#109). macOS has no request for it:
you add the binary by hand in System Settings. It is a far broader grant than the others. It is
needed for the commands that read local data, which say so when you run one, and for using what
was given to `safari-browser` itself; `setup` ends with 1 until it is there. If the app that
starts your runs has Accessibility, `safari-browser` needs no permissions of its own; the commands
that read local data then need Full Disk Access for that app.

Which subject should hold that grant depends on how the binary is signed, and
the four commands say which case you are in when they refuse. An ad-hoc build
(what `make install` produces) is identified by its code hash, so a grant given
to it stops applying after a rebuild; a Developer ID signed build (`make
install-signed`, see [Which install target?](#which-install-target-119)) is
identified by an identity and keeps the grant. Granting to the terminal app
instead always works but hands the terminal read access to every file on the
system.

`setup` is the **only** command that raises a permission dialog. Every other
command detects and refuses with guidance instead, because a background
automation run must never pop an alert — a dialog you asked for by typing
`setup` is not an interruption. Nothing else changed about that.

Three things regularly look like bugs and are not:

- A grant applies at **process start**, so the status printed immediately after
  granting still says NOT granted. Re-run to confirm.
- The entry in System Settings is `safari-browser`, and the app that starts a run can have
  an entry of its own. `setup --check` shows both and says which one is used. It also prints
  the path of the running executable, with symlinks resolved.
- macOS offers the Screen Recording prompt **once per app, ever**. If it never
  appears, use `--open-settings` and add the binary with `+`.

Both install targets re-sign the copied binary, because TCC keys a grant to the
code signature — an unsigned copy is a different subject with no permissions.
Both also stage the new binary alongside the destination and land it with `mv`,
never writing the canonical path directly. Two reasons: `cp` writes in place and
reuses the inode, and macOS caches signature validation per inode, so
overwriting an inode still held open by a running process (the persistent daemon
holds one for up to its 600s idle timeout) makes the *next* launch die with
`load code signature error 2` — SIGKILL, exit 137, no readable error at the
point of failure (#121). And writing the canonical path first would mean a
failed signing leaves a broken binary on your `$PATH` with the working one
already deleted.

### Multi-window Targeting (#17 #18 #21 #23 #79)

When Safari has more than one window, every subcommand that reads from or
drives a document accepts one of these mutually exclusive global flags:

```bash
safari-browser <cmd> --url <substring>  # tab whose URL CONTAINS this text (see below)
safari-browser <cmd> --window <n>       # current document of the Nth window (1-indexed)
safari-browser <cmd> --window <n> --tab-in-window <m>   # window N's Mth tab — "wN.tM"
safari-browser <cmd> --window-id <id>   # current tab of the window with this stable id (#352)
safari-browser <cmd> --window-id <id> --tab-in-window <m>
safari-browser <cmd> --tab <n>          # deprecated: the same as --document
safari-browser <cmd> --document <n>     # document N in Safari's document collection
safari-browser <cmd> --profile <name>   # restrict to windows of named Safari profile (#47)
```

To use one profile without writing the flag each time, see
[A preferred profile](#a-preferred-profile-554).

**`--url` is a substring match against the URL** — not the whole URL, and not
the page title. `--url plaud` matches `https://app.plaud.ai/…`; `--url "My
Notes"` matches nothing even when that is exactly what the tab is called.
Stricter variants: `--url-exact`, `--url-endswith`, `--url-regex`.

A miss therefore reports `No Safari document matches "…"` — the flag ran and
found nothing. That is a different failure from an unsupported flag, which
reports `Unknown option`. Reading the first as the second sends you looking
for a missing feature instead of a better substring (#71); the error now says
which one happened and lists each tab's `window N tab M` coordinates so you
can retarget positionally (#72).

**To target "window 1, tab 3"** use `--window 1 --tab-in-window 3`. Run
`safari-browser documents` first — its `wN.tM` column is exactly these two
numbers.

**To keep targeting the same window while others move** use `--window-id`
(#352). `--window N` counts windows from the front when a command starts, so a
window raised between two commands (by you, or by a command with `--foreground`)
changes what N names. Within one command it does not, in most commands (#354):
a command that reads or acts on a tab reads the id of the window that is N when
it starts and addresses that id from then on, failing with
`No Safari document matches "window N (window id W at command start)"` if the
window closes mid-command. `--tab-in-window M` stays a position inside that
window. When the id cannot be read at start, the command prints one note on
stderr (the id of window N could not be read when the command started, so
`--window N` is looked up by its position at each step; a window raised
mid-command can take its place) and N stays a position (`exec` says instead that
each step, and each check of a step, looks for window N itself, when the steps run one
by one and the script, as it is written, has it looked for more than once); with `--profile`, a
listing of the windows that times out or fails at that point is the command's
error instead. Some commands handle
the window themselves and are not pinned; the list is closed: `js`, `wait` and
`save-pdf` (anchored at command start, with a current-tab check); `tabs`,
`tab focus`, `tab new` and `open --new-tab` (they read the window's id
themselves); `tab <N> --window N` without `--profile` (one Apple event that
names the window by position); `open --new-window`, `documents` and
`wait <ms>` (no existing tab); `pdf-cache get`; a command given no targeting
flag (it runs only with one window open, #287). `close`, `screenshot`, `pdf` and `upload` (on
every path) are pinned, and then act on the window by that id (#353).
`--window-id` takes Safari's own window id, which does not change while the
window is open: read it from `documents --json` (`window_id`). A missing id, or
a window outside `--profile`, fails with `No Safari document matches`; it never
falls back to the front window. `close`, `screenshot`, `pdf`, and `upload` on
its native path (`--native` or `--allow-hid`) find the window by its id and act on it by that id
(#353).

**Identity-anchored `--url` / `--document` resolution (#79)**: a `--url` or
`--document` match resolves to the tab's *identity* (`tab T of window id W`,
using Safari's stable window id), not its z-order position — so
multi-round-trip commands (`js --large`, a `js` whose result is over 131072 UTF-16 units, chunked reads) keep hitting the same tab
even if you click other Safari windows mid-command. Every round-trip
re-verifies the tab's URL (case-sensitively) in the same AppleScript; on a
miss (window closed, tab moved, or navigated to a non-matching URL) the
command re-resolves once **within the same window and profile** and
otherwise fails closed with `targetTabChanged` — never a silent wrong-tab
dispatch. Explicit `--window N` / `--tab-in-window M` stay positional
**by design**: `--window N` means "whatever window sits at this position when
the command starts" (#354; at each step when its id cannot be read, and in the
commands the list above excepts), and `--tab-in-window M` means "whatever tab sits at
this position in that window" at each step.

Known boundaries: a same-tab navigation to a URL that *still matches* your
pattern resets the page's JS context between round-trips — the guard cannot
distinguish it (tracked in #82 with the navigation family); on strict
same-URL duplicates within one window, a re-resolve after a tab shift may
follow the duplicate (Safari tabs have no stable id — window identity is
the strongest available anchor).

`--profile` (#47) is orthogonal — combine with any other lock flag to
disambiguate same-URL tabs across Safari profiles. **Detection mechanism**:
Safari names the window of a named profile `<profile> — <page-title>`. The
title of its current tab is taken off the end, and what is in front is the
profile; a window that has no current tab is judged by its name alone. When the
title is not at the end of the name (the page changed it in all three readings,
or Safari cut one of the two), the profile is what is in front of the first
` — `; a window whose title holds ` — ` itself then counts as one without a
profile, so `--profile` does not select it. AppleScript has no `current profile`
property (verified Safari 18), so this is the only reliable mechanism.
Every command that works on a page or a window honours it. Three do not take it as
it is: `open --new-window --profile P` needs `--allow-hid` or
`--allow-unscoped-window`; `pdf-cache get` refuses it, because it reads only the
cache of the default profile; and `is dialog` has no such flag (use `dialog list
--profile P`). A step of `exec` without a target of its own
uses the profile of the run.

**With several windows open, a command has to say which one it is for** (#287). Without a
target flag it does nothing, fails, and lists the windows with the flags that name them.
Commands that only read are no exception. `--profile` is enough, and so is a
[preferred profile](#a-preferred-profile-554), which counts for the commands that accept `--profile`. For the window
in front, whichever it is: `--window 1` (with a preferred profile, the first window of that profile). The examples of this file leave the target out.

With one window, commands without a flag use `document 1`, its current tab. After `open` that is not the
page that was opened, so for 30 minutes a command that would change the page in front, `js` among them, stops and says so, unless that page is the one that was opened last (#494). Read-only
queries (`get url`, `get title`, `get source`, etc.) say on stderr which tab they read, and use document-scoped access (`get title` asks the tab, because Safari puts the profile in front of the name of a window's document), so
with a target they still return even when the front window has a modal file dialog sheet open (the
classic `#21` hang).

```bash
# Discover which documents are currently open
safari-browser documents                # [1] https://… — title (per line)
safari-browser documents --json         # machine-readable [{index, url, title}]

# Target by URL substring (most common)
safari-browser get url --url plaud      # https://web.plaud.ai/
safari-browser click "button.upload" --url plaud
safari-browser js "document.title" --url plaud

# Target by window or document index
safari-browser get title --window 2
safari-browser fill "input#email" "user@example.com" --document 3
```

`documents --json` and `tabs --json` include a `blocking_dialog` object on
**every row**:

```json
{"state":"present","window_id":72,"messages":["Example alert"],"reason":null}
```

`window_id` is the retained stable Safari window ID, not its current listing
index. All rows from a window share its observed state. `present` means that a
visible native dialog was found; `clear` requires a complete observation of
that window and has an empty `messages` array. `unknown` means the observation
could not establish its state, with a `reason` such as `disabled`, `locked`,
`unavailable`, `denied`, `incomplete`, `missingID`, or `notobserved`. A missing
window ID is JSON `null`; unknown rows have no reported messages. This snapshot
does not establish whether every tab is blocked or whether a background tab
has a pending dialog that Safari has not exposed yet.

Each nonempty listing uses one bounded observation without switching tabs or
dismissing dialogs. Text output appends `[dialog: "…"]` or `[dialogs: N]` only
for a confirmed visible dialog, with a legend on stderr. Clear and unknown
rows retain their original text; `tabs` keeps its first three TSV fields and
puts a confirmed-dialog annotation in a fourth field. Unknown observations
are explicitly reported on stderr, so an unmarked text row does **not** prove
that its window is clear. Use JSON for a per-window state and reason.

Setting `SAFARI_BROWSER_NO_DIALOG_PROBE=1` skips the observation and its text
warnings, preserving the original text format. JSON still reports `unknown`
with reason `disabled`. The daemon's in-process `exec` documents step uses the
same JSON encoder and observation; its explicit per-request probe setting
takes precedence over the daemon process environment. Bare `tabs --daemon`
continues to render in the client after its AppleScript requests.

`tabs`, `tab <n>`, `tab new`, and `open --new-tab` only accept `--window`,
`--window-id`, and `--profile` because they are window-level UI operations;
`open --new-window` accepts no targeting flag. With several windows open it needs
`--allow-unscoped-window` (#287), and with `--profile` it fails
without opening anything, because Safari's scripting cannot be told which profile
a new window opens in (#383): use `open <url> --new-tab --profile P` to open the page
in an existing window of that profile, add `--allow-unscoped-window` to open
a new window in whichever profile Safari picks, or `--allow-hid` to open one of
that profile through Safari's File menu (#321). The last needs Accessibility,
brings the new window to the front, and knows the English and Traditional
Chinese menus; it opens the page only when it can tell which window is the new one. Supplying a flag that names a
tab (`--url`, `--url-exact`, `--url-endswith`, `--url-regex`, `--tab`,
`--document`, `--tab-in-window`) is rejected with a usage error.

`close`, `screenshot`, `pdf`, and `upload --native` **accept the full
targeting surface** (`--url`, `--window`, `--tab`, `--document`) via
the native-path resolver introduced in #26 — the resolver maps every
targeting flag to a concrete `(windowIndex, tabIndexInWindow)` pair
before dispatching the keystroke / AX operation. Multi-match `--url`
patterns fail closed with `ambiguousWindowMatch` listing every
candidate, rather than silently picking first-match — deterministic
automation behavior.

URL matching is case-sensitive (AppleScript's native behavior).
Substring match — no regex — so `--url plaud` matches any URL containing
"plaud". If no document matches, you get a `documentNotFound` error
whose description lists every currently open document so you can fix
the pattern (URLs are listed shortened, since a query can be a credential: a
query or fragment, credentials, path parameters such as `;jsessionid=…`,
`data:` / `javascript:` content and a long tail are replaced by `…`;
`safari-browser documents` prints them in full).

```bash
# Storage targeting (#23) — critical for per-origin tokens
safari-browser storage local get token --url plaud   # Plaud's token
safari-browser storage local get token --url oauth   # OAuth provider's token

# Wait targeting (#23)
safari-browser wait --for-url "/dashboard" --url plaud

# Snapshot targeting (#23)
safari-browser snapshot --url plaud
safari-browser snapshot --page --document 2

# Upload split path (#23 → #26) — both paths accept full targeting
safari-browser upload --js "input[type=file]" file.mp3 --url plaud
safari-browser upload --native "input[type=file]" file.mp3 --url plaud  # #26
safari-browser upload --native "input[type=file]" file.mp3 --window 2

# Window-scoped operations (#23 → #26)
safari-browser close --url plaud             # closes the plaud tab
safari-browser screenshot --url plaud out.png  # captures plaud's window
safari-browser pdf --url docs --allow-hid out.pdf
safari-browser close --window 2              # closes window 2's current tab
safari-browser screenshot --window 2 out.png # captures window 2
safari-browser pdf --window 2 --allow-hid out.pdf
```

Once these commands have resolved their target they name the window by
its stable id (`window id W`) in every step, not by its position (#353):
a window raised between two steps no longer redirects the later ones, and
a window that closed fails the command with `No Safari document matches`
before anything is closed, typed or captured, and so does a window that
is still open but no longer has the tab the target named. With no
targeting flag they act on the front window, and only with one window
open (#287). One limit: once
`pdf` has used the menu or `upload`'s file dialog is on screen, a window that
disappears stops the command with a message of its own, not with
`No Safari document matches`.

`pdf` and `upload --native` briefly **raise the resolved window to the
front** before they use its dialog. The menu of
Safari acts on the front window, so the raise is part of the
operation, not just identification. When the target is a background tab within that window,
they also switch to that tab first (`set current tab of window id W`) —
a passively interfering side effect transitively authorized by
`--native` / `--allow-hid` in the non-interference spec. Before it
opens the menu and before it presses Open, a native upload checks that the
resolved window is still open and is Safari's front window, that it still
shows the page the file dialog belongs to, that Safari is the frontmost
application and that the clipboard is still its own; when any of these
fails it presses nothing further. While the menu is open Safari answers
nothing, so there the window is known by the id that macOS has for it.

`close` raises nothing and switches no tab: it closes the tab it
resolved, in one step, and a background tab closes without changing the
tab you are looking at (#348). A tab found by `--url` (or the other URL
flags) is checked again in the step that acts on it: when the tab in
that position no longer satisfies the flag, or shows another page than
the one that was found, the command fails with a "Target tab changed"
error and does not look for the tab again. The error says what
had been done by then: nothing, for `close`, `pdf` and `open`; for a
native upload, whether its tab script had already run; the file input was
not clicked then. With `--url` a page may write
something else behind the `#` of its address until the file dialog of
`upload` or the export of `pdf` begins; from then on, and with
`--first-match` or `--url-regex`, the whole address has to stay. Two tabs
with the same address cannot be told apart, nor, where that part may
change, two that differ only there.

A dialog in the window can keep a tab open: Safari takes the close and
carries it out when the dialog is answered. `close` then fails after
about a second (#595). Look at the window with `dialog list`, and do not
repeat the close: Safari can still carry out the first one.

The tab counts as closed when its window is gone, or has fewer tabs and
the address of the tab is there less often than before. Safari has no id
for a tab, so another tab with the same address that closes at the same
moment counts as well.

For manual testing in an isolated Safari session, see
[the close acceptance script](Tests/close-modal-live.py). It opens a fresh
fixture for each case (ordinary, file chooser or print panel). The operator
opens any panel and explicitly confirms the fixture id. The script sends one
close and never presses a button or cleans up a window.

`screenshot` deliberately does **not** tab-switch — it observes without
interfering. A `--url` that resolves to a background tab is refused,
because a window screenshot shows only the tab that is visible. Switch
to the tab first, or use document-scoped commands (`snapshot --url`,
`get text --url`, `get source --url`) that read via JavaScript without
touching window focus. With `--full` or `--element` the page is read and
scrolled in the window that was resolved. For a tab target each of those
steps first checks, in the same script, that the tab is still there,
that it is still the window's current tab and, for a tab found by its
URL, that it passes the check above; otherwise the step does not run. The
tab is checked in this way once more right before the picture is taken,
also without `--full`; only when Safari gives no id for the window is it
not. Every targeting
flag counts as a target: `--profile` given alone, `--url-exact`,
`--url-endswith` and `--url-regex` are resolved before anything is
captured, and the window they name is the one captured (before #353
`screenshot` captured the front window whatever they named, #233).

`screenshot` (R7) uses the **AXUIElement private SPI**
(`_AXUIElementGetWindow`) to map AppleScript window indices to CG
window IDs **without raising the window**. Both `screenshot --window N`
and default `screenshot` (no flag) use AX when Accessibility is
granted — eliminating the silent wrong-window failure modes that
bedevil bounds- and title-based matching (see #23 verify R1-R6 for
the saga). Without Accessibility, `screenshot` (no flag) falls back
to the legacy CG name-match resolver; `screenshot` with any targeting
flag that finds its tab or window throws `accessibilityNotGranted` with grant
instructions.
`--element` and `--content-only` need Accessibility with and without a
targeting flag, and the error names the flag.

When `--full` is combined with AX-resolved targeting, window bounds
read/write also go through AX (`kAXPositionAttribute` /
`kAXSizeAttribute`) on the same element that was resolved for CG
capture — eliminating the R6 cross-API mismatch where resize could
hit a different window than the capture.

The window is found by the id that Safari gives it, which is its window
number. When Accessibility lists no window with that number, the command
says so and captures nothing. Only when Safari gives no id is it found by
its bounds: when several AX windows have them and their names do not tell
them apart, the command throws `windowIdentityAmbiguous`; when none has
them, it throws `noSafariWindow`. It does not guess. Previous rounds silently fell back to
"guess by AS-index = AX-index" — R7 removes that path entirely.

```bash
# Grant once via System Settings → Privacy & Security → Accessibility,
# then `screenshot --window N` captures that window by its number, without
# bringing it to the front. What macOS gives for a minimized window, or one
# on another Space, was not tried.
safari-browser screenshot --window 2 background.png
```

If you don't want to grant Accessibility, use document-scoped commands
that don't need a CG window ID: `snapshot --url <pattern>`, `get text
--url <pattern>`, `get source --url <pattern>`, etc. — these read the
page itself without crossing the window-ID boundary.

`screenshot` with no targeting flag still works without Accessibility —
it captures the current front Safari window via legacy CG name match.
With any targeting flag (`--window`, `--window-id`, `--url` and its
variants, `--tab`, `--document`, or `--profile` alone) it needs
Accessibility and fails without it; it does not capture the front
window in the target's place.

### Wait

```bash
safari-browser wait <ms>                 # wait milliseconds
safari-browser wait --for-url <pattern>  # wait for URL match
safari-browser wait --for-url "/done" --poll-ms 200  # URL checks only, 100–500 ms (default 500)
safari-browser wait --js <expr>          # wait for JS truthy (one expression)
safari-browser wait --timeout <ms>       # bounds when a poll after the first may start (default 30s); the command can end later

# Randomized pacing between steps (#182): one duration drawn from a Cauchy
# distribution doubly truncated to [--min, --max] ms. --median is the median
# of the truncated distribution. Defaults: 2000..60000 ms, median 3000, scale 800.
# Out-of-range draws are discarded, never clamped, so no delay piles up on a bound.
safari-browser wait --jitter cauchy
safari-browser wait --jitter cauchy --min 1500 --max 20000 --median 4000
# --max is the only cap (--timeout does not apply). --scale may be at most
# 100 × (--max − --min). --seed is for tests only: each wait is its own process,
# so the same seed gives the same delay every call — never use it to pace a script.
# Without --scale, the scale is 0.8 × the distance from --median to the nearer
# bound (800 for the defaults), so short intervals no longer inherit an unsuitable fixed scale.
# An explicit --scale that makes the median unreachable is an error that prints
# the achievable range. When the middle half of all delays spans less than
# 5% of the median or one nanosecond, a "nearly fixed" warning is printed.
# Numerical representability checks still apply. A --max over one hour
# (3600000 ms) requires --allow-long-wait: the heavy tail makes a long draw
# a matter of time.
# The underlying Cauchy location can lie outside the configured bounds; the
# solver checks the full attainable truncated-median range.
# Bounds are parsed as Double milliseconds. Sleep quantizes to the nearest
# interior integer nanosecond; at least two such durations must exist.
# Large millisecond offsets remain limited by Double precision.
# This clock quantization is separate from the continuous distribution, and
# OS scheduling can make actual elapsed time longer than the requested sleep.
# Seeds are reproducible within the same supported numerical environment.
# Target flags (--url, --window, ...) are accepted but ignored in this mode.

# Multi-window targeting (#23): wait polls the targeted document, not
# the front window, so you can wait for a Plaud redirect while some
# other window has focus.
safari-browser wait --for-url "/dashboard" --url plaud
safari-browser wait --js "window.loaded" --document 2
```

### Automatic command pacing

Automatic spacing is **off by default**. Turn it on for one command, with a flag in front of
the command, to add one bounded Cauchy delay after it; for `exec`, after each step that runs:

```bash
safari-browser --pacing cauchy click "#next"
safari-browser --pacing cauchy --pacing-min-ms 1500 --pacing-median-ms 4000 --pacing-max-ms 20000 exec --script steps.json
```

A step of a script can have its own, `{"cmd": "click", "args": ["#next"], "pacing": "cauchy"}` or
`"off"`, which wins for that step. The flags are read only in front of the command, and they win
over the variables below, which do the same for everything that runs in their environment:

```bash
export SAFARI_BROWSER_PACING=cauchy
safari-browser exec --script steps.json

# Disable for just this invocation, including any exec children.
SAFARI_BROWSER_PACING=off safari-browser documents

# Change the bounds and truncated median (milliseconds).
SAFARI_BROWSER_PACING_MIN_MS=1500 SAFARI_BROWSER_PACING_MAX_MS=20000 \
  SAFARI_BROWSER_PACING_MEDIAN_MS=4000 safari-browser exec --script steps.json

# Disable for later invocations.
unset SAFARI_BROWSER_PACING
```

| Environment variable | Default / meaning |
|---|---|
| `SAFARI_BROWSER_PACING` | Unset, empty, or `off`: disabled; `cauchy`: enabled. Other values are errors. |
| `SAFARI_BROWSER_PACING_MIN_MS` | 2000 ms |
| `SAFARI_BROWSER_PACING_MAX_MS` | 60000 ms; at most 3600000 ms (one hour) |
| `SAFARI_BROWSER_PACING_MEDIAN_MS` | 3000 ms, strictly between the bounds |
| `SAFARI_BROWSER_PACING_SCALE_MS` | 0.8 times the distance from the median to the nearer bound |

Each has its flag: `--pacing`, `--pacing-min-ms`, `--pacing-max-ms`, `--pacing-median-ms`,
`--pacing-scale-ms`. A number flag needs pacing to be on. When a step of a script has
`"pacing": "cauchy"`, the numbers are checked before the first step runs.

The parameters use the same distribution, representability checks, and
nearly-fixed warning as `wait --jitter`. There is no global seed or
`allow-long-wait` setting. When pacing is disabled, its numeric parameters are
ignored, so a single `off` override also disables inherited invalid settings.
Enabled settings and the draw are checked before the operation executes.

Successful commands and runtime failures both wait once; after a completed
wait, their output and exit status remain unchanged. Help, root and command-group usage, parser
errors, explicit `wait`, daemon management commands, and long-lived hosts do
not gain an extra wait. Hidden MCP wrappers pace their eligible inner command
once. An `exec` container does not add another wait after its batch, and
conditionally skipped steps do not wait.

Command completion and command-duration traces include the wait; MCP responses
and buffered output can therefore arrive after it. Tab switching and new-tab
actions are ordinary paced operations.

With pacing enabled, for the run or for one of its steps, `exec` chooses its local step-by-step path
before sending any batch RPC. Each child still has ordinary daemon routing,
but each child pays process and connection overhead instead of using the
single `exec.runScript` optimization. With `off` for the run and no step with `"cauchy"`, the
original batch path is used.
No transmitted batch is retried to change its pacing mode.

MCP hosts inherit pacing from their launch environment; restart a host to
change it. `--pacing` in front of `mcp` is an error, and the tools have no option for it; a step
of a script given to the `exec` tool can have its own. The existing tool timeout includes all pacing waits and is not
extended automatically. Budget command execution **plus the configured maximum
delay**, and for an `exec` batch include every eligible step. For example,
`SAFARI_BROWSER_PACING=cauchy safari-browser mcp --timeout=90` leaves room for
one default maximum delay plus command execution; longer batches need their
own budget. A timeout or cancellation during pacing can happen after effects
already occurred; it does not undo or replay the operation. Existing OS signal
handling is unchanged.

This is per-caller spacing, not a shared rate limiter for concurrent processes,
and it does not guarantee avoidance of remote anti-bot measures.

### Storage

```bash
safari-browser cookies get [name]      # get cookies
safari-browser cookies get --json      # as JSON object
safari-browser cookies set <n> <v>     # set cookie
safari-browser cookies clear           # clear all
safari-browser storage local get/set/remove/clear <key> [value]
safari-browser storage session get/set/remove/clear <key> [value]
```

### Settings

```bash
safari-browser set media dark          # force dark mode
safari-browser set media light         # force light mode
safari-browser config                  # the profile that commands use without --profile (--json)
```

#### A preferred profile (#554)

When Safari has windows of more than one profile, a command without a target acts on
the window in front, whoever it belongs to. Set the profile once, and every command that
accepts `--profile` uses it when the flag is not given:

```bash
mkdir -p ~/.config/safari-browser
echo '{"profile": "Work"}' > ~/.config/safari-browser/config.json   # the name as `SAFARI_BROWSER_PROFILE= safari-browser documents --json` lists it

SAFARI_BROWSER_PROFILE=Home safari-browser get url   # for one command, or exported for a shell or an MCP server
SAFARI_BROWSER_PROFILE= safari-browser documents     # an empty one: every profile, whatever the file says
```

- The flag wins over the variable, and that over the file.
- When no window belongs to the profile, or what is set cannot be used (a mistyped key, a
  file that is no JSON), the command stops. It does not go on in another profile.
- The steps of `exec` and `script run` keep to the profile, also those that name a tab of
  their own.
- `open --new-window` stops as with `--profile`: Safari picks the profile of a new window.
- `pdf-cache get` refuses a tab, as it refuses `--profile`: it reads the cache of the default
  profile only. `save-pdf` saves what the tab shows.
- Looking for the windows of a profile is one more question to Safari in most commands.
- `is dialog` takes no `--profile` and does not look at the setting: it says what is open in
  the window in front, whoever it belongs to. `dialog list` takes `--window-id`.
- Without a setting nothing changes, but that a `--profile` of nothing but spaces is refused.

### Debug

```bash
safari-browser console --start         # capture log/warn/error/info/debug
safari-browser console                 # read ([warn], [error] prefixed)
safari-browser console --tail 20       # read the last 20 messages without clearing the buffer
safari-browser console --clear
safari-browser errors --start          # capture JS errors
safari-browser errors                  # a message with several lines: the further ones are indented
safari-browser errors --tail 5         # count messages, including multiline errors, before rendering
safari-browser mouse move <x> <y>     # mouse events
safari-browser mouse down / up / wheel <dy>
```

### Daemon (opt-in, Phase 1)

Long-running daemon that reuses compiled AppleScript handles and can avoid repeated `osascript` launches. The benefit depends on the workload; use the performance benchmark below instead of assuming a fixed startup saving. Routing follows the existing flag, environment and live-socket detection rules.

```bash
safari-browser daemon start            # fork detached, listen on Unix socket
safari-browser daemon status           # pid, uptime, request count, last request
safari-browser daemon logs             # print the full current daemon log
safari-browser daemon logs --tail 50   # read only the last 50 lines, starting at the end of the file
safari-browser daemon stop             # shut down + clean socket/pid

# Route a single command through the daemon
safari-browser documents --daemon

# Or set once, every future command auto-routes if socket is live
export SAFARI_BROWSER_DAEMON=1

# Namespace (two agents can run independent daemons)
SAFARI_BROWSER_NAME=alpha safari-browser daemon start
SAFARI_BROWSER_NAME=beta  safari-browser daemon start
```

The log stays on disk. Of each text in a result it keeps the first 256 bytes, but only the size of the second and later
pieces of a result above 256 KB, and of the arguments, values and errors of the steps of `exec`. The code
that was run is replaced by its size, but an error of `js` can quote a piece of it, texts in it included, and that stays
in the result. Addresses of the form `scheme://…` lose their query, fragment and credentials there
(`https://h.example/p?…`), because those can sign someone in, and of a `data:` or `javascript:` address only that word stays, up to the end of the line, or up to
the quote that ends it when it stands in `"…"`: a second line of such an address is logged. (`data:` with a space, a `"`, a `<` or a `>` right behind it is taken for text and stays.) A secret that is part of a path, of an error, which has the address that you gave (`--url …`) as it is, of an address of another form (`/reset?token=…`, `mailto:…`, `about:blank#…`) or
of the text of a page can still be in it, so look at it before you give it to someone.
`SAFARI_BROWSER_DAEMON_LOG_FULL=1` logs everything.

**Phase 1 command coverage** (routed through daemon when enabled):
`snapshot`, `click`, `fill`, `type`, `press`, `js`, `documents`, `get url`, `get title`, `wait`, `storage`.

The daemon's `--socket-dir` (or inherited `TMPDIR`) must resolve to an existing
directory. Regular files, FIFOs, and symlinks to non-directories are rejected
before daemon launch or dispatch, even with `--allow-unsafe-socket-dir`; that
flag only relaxes the world-writable check. The existing `stat` lookup follows
symlinks, so a link to a directory uses the target's permissions and a dangling
link remains missing/not statable. These preflight checks do not lock the path
against replacement afterward.

**NOT covered** (fall through to stateless path even with daemon on):
`screenshot`, `pdf`, `upload --native`, `upload --allow-hid`.

Ordinary daemon requests share one 15-second deadline across connection, handshake,
transmission, and the complete response; `exec` has an explicit 60-second deadline.
Partial bytes do not restart the clock. A connection failure, incompatible handshake,
or unknown method before execution falls back with `[daemon fallback: <reason>]`, and so
does a socket that belongs to another user.
A daemon of another build is an incompatible handshake (#304): the CLI sends nothing and
runs stateless. Since #320 the two compare the binary itself, so a rebuild that changes the
compiled code counts as another build even without a version stamp, and a build from a changed working tree can use the
daemon that it started. A daemon from before #320 does not name its binary, and there the version stamp still decides:
stop such a daemon once after the update. Restart the daemon with `daemon stop` and `daemon start`. From a CLI that
includes #304, `daemon stop` and `daemon status` reach a daemon of any build whose handshake
they can decode (an older CLI cannot stop a newer stamped daemon:
use the newer binary, or wait for the idle timeout).
Once any request bytes have been sent, a timeout, lost response, or invalid reply
reports an **unknown execution outcome** and does not rerun the operation. The original
operation can still finish in Safari; inspect its result before retrying. Handler
errors also propagate without replay. Idle >10 minutes → daemon auto-exits.
The production daemon retains a five-second shutdown watchdog even if an AppleScript
is blocked. Embedded server instances perform teardown without terminating their
host process. `make test` and `make test-unit` require a completed XCTest suite
summary in addition to exit 0, so early process termination cannot report a pass.
The compiled AppleScript cache runs on the main thread, including compilation and
reuse, so repeated scripts that use `delay` complete normally (#130).

### Performance timing and benchmarks

Set `SAFARI_BROWSER_TRACE_TIMING=1` to append a bounded timing summary to stderr.
Normal stdout and command behavior are unchanged; timing is off by default.

```bash
SAFARI_BROWSER_TRACE_TIMING=1 safari-browser wait 0
python3 scripts/benchmark-performance.py --binary .build/debug/safari-browser --samples 20 --warmups 3 --timing both
# Explicitly include an owned localhost Safari fixture for read-only queries:
python3 scripts/benchmark-performance.py --binary .build/debug/safari-browser --samples 5 --warmups 2 --timing both --live
```

The report separates fresh CLI processes, cold/warm daemon or MCP hosts, failures
and GUI skips. Daemon `status` measures transport/lifecycle, not AppleScript speed;
`--live` compares direct and warm-daemon page reads. No upload, PDF or Print is
benchmarked. See [the measurement contract](docs/performance.md) for the trace
schema, limits, cleanup rules and interpretation.

### Exec scripts (multi-step automation)

`safari-browser exec` runs a JSON array of step objects in one invocation with shared target resolution, variable capture (`$name`), and minimal conditional flow (`if:` with `contains` / `equals` / `exists`). Designed for agents and CI that need deterministic multi-step automation without bash plumbing.

```bash
# Heredoc style
safari-browser exec --url plaud <<'JSON'
[
  {"cmd": "get url", "var": "u"},
  {"cmd": "js", "args": ["1+1"], "if": "$u contains \"plaud\""},
  {"cmd": "click", "args": ["button.upload"]}
]
JSON

# From file
safari-browser exec --script /tmp/login.json --url plaud
```

In the code of a `js` step and in the condition of `wait --js`, `$name` is a string of JavaScript, quotes included, so the text of a page cannot become code:

```json
[
  {"cmd": "get title", "var": "title"},
  {"cmd": "js", "args": ["return 'Title: ' + $title"]}
]
```

`'Title: $title'`, with the reference inside a string, is an error that says how to write it. A captured number is a string too: `Number($n) + 1`; so is a captured `false`, which counts as true: compare it, `$ok === 'true'`. As the key of an object write `{[$k]: 1}`. Code that is only `$name` is that text and does not run it. `${raw:name}` inserts the text as it is, for a script that builds code on purpose; do not use it for text that comes from a page. A condition of `wait --js` with a `$name` in it has to be an expression, not a statement such as `return …` or `…;`; a condition without `$name` is not checked for that, one with only `${raw:name}` neither. Every other argument gets the text itself.

A captured text that begins with `-` would be read as an option of the step's command, so such a step stops with `valueReadAsOption` when the argument begins with the reference. Where the text may begin with `-`, a negative number for example, put `"--"` in front of the arguments that are not options: `{"cmd": "fill", "args": ["--", "#amount", "$n"]}`. For the value of an option write `--url=$v`. In the code of `js` and `wait --js`, `$name` is a string that begins with a quote, so this does not concern it; it does concern `${raw:name}` at the start of the code of a `js` step, or of the condition in `"cmd": "wait", "args": ["--js", "${raw:name}"]` or `"cmd": "wait --js"` (write `"cmd": "wait", "args": ["--js=${raw:name}"]`).

Both exec paths preserve diagnostics on stderr while stdout remains a single JSON
array. Daemon exec uses a request-local dialog gate and the internal compiled script
runner; it does not open a nested connection to itself. Every new request gets fresh
warning state, and diagnostics are returned on success and handler failure (#136).
Exec forwards the caller's `SAFARI_BROWSER_NO_DIALOG_PROBE` and
`SAFARI_BROWSER_DIALOG_PROBE_DEBUG` settings, each enabled only by exactly `1`.
Unset values explicitly mean false even if the daemon started with either setting
on. Only these two booleans are sent, and each request is isolated. Older clients
that omit `dialogProbe` retain the daemon environment defaults; malformed options
are rejected before any step executes (#143). After upgrading the executable,
restart each existing daemon namespace with `daemon stop` followed by `daemon start`
before relying on these settings: a daemon still running the older executable
ignores the new options.

Output: single JSON array on stdout, one entry per executed/skipped step (`{"step": N, "status": "ok"|"error"|"skipped", "value": ..., "var": "..."?}`). The exit code is 1 when an entry has `"status": "error"`, whatever its `onError` says. Default cap of 1000 steps (override with `--max-steps`). With the daemon active, a script made only of `js`, `documents`, `get url/title/text/source`, `click`, `fill`, `type`, `press` and the `storage` subcommands (for the argument shapes `exec` accepts; no positional argument may start with `-`; no step with a `before`, an `after` or a `dialog`) runs in one request on the daemon (a `--url` target is resolved at the first step that needs it, and its place is used again as long as the tab there, whichever it is by then, shows the address that the first one showed, #170); other scripts normally run one subprocess per step, so daemon opt-in still amortizes per-step cost. The two paths are not guaranteed to give the same results (#220). `screenshot`, `pdf`, `upload` fall through with `unsupportedInExec`. See `openspec/specs/script-exec/spec.md`.

Local `exec` can handle a plain delay such as `{"cmd":"wait","args":["250"]}` without launching a child.
This applies only to one nonnegative decimal millisecond argument with no target or flags.
Timing traces keep the child process so the trace still records its PID.
URL, JavaScript and jitter waits keep their existing dispatch behavior.

A step can say what has to be true before it runs and after it ran, and the run ends when it is not (#493):

```json
{"cmd": "click", "args": ["#save"],
 "before": {"js": "document.querySelector('#id').value", "equals": "123456"},
 "after": {"js": "document.querySelector('.status').textContent", "equals": "Saved", "within": 10000}}
```

The CLI asks for `after` again and again until its time, in milliseconds, is over. A timer inside of the page would run slowly in a tab that nobody sees. The code runs with the target flags of the step, looked up again at each question, and what it gives has to be the same text byte for byte; only line breaks at the ends are not compared. A check that cannot be asked ends the run as well, also with `"onError": "continue"`. When the step itself fails and `onError` is `continue`, `after` is asked all the same, and the run goes on only when it holds: a click that timed out can have done its work, or not.

A step can also answer the dialog that its page opens, an `alert` or a `confirm` (#493). The page stands still until then, so no later step could do it:

```json
{"cmd": "click", "args": ["#send"],
 "dialog": {"from": "https://forms.example", "message": "確定送出？", "button": "好", "within": 10000}}
```

The button is pressed only when all three are the same as on the screen: the address in the heading of the dialog, the whole text of the page, and one button with this title. To see them, run the step once with a text that is not right, on data that may change, because the command itself does run: the error quotes the heading, the text and the buttons, each by itself. When something is different, when no dialog comes in time (`within`, in milliseconds), or when a second one follows, the run ends with `dialogNotPressed` or `dialogNotOver`, whatever `onError` says. No other dialog is answered; with `dialogNotOver` the first one was answered, or may have been, so look at the page before you run the script again. A `prompt` is never answered, because it has a field. It is for `click`, `fill`, `js`, `press` and `type`, needs the Accessibility permission, and the window has to show the tab of the step.

### Scripts with a name (`script`)

A script that you need a second time can have a name, a place and parameters (#493).

```bash
safari-browser script save change-date --script /tmp/steps.json --to project   # or --to global
safari-browser script list                                                     # name, place, description, parameters
safari-browser script show change-date
safari-browser script run change-date --arg id=123456 --arg-env password=FORM_PASSWORD --url forms.example
```

| Place | Folder | For |
|---|---|---|
| project | `.safari-browser/scripts/` at the top of the repository | this project; looked at first |
| global | `~/.config/safari-browser/scripts/` | every project of yours |
| a plugin | `--dir "<plugin>/safari-scripts"` | the scripts that a plugin brings; with `--dir` only that folder is used |

The file is what `exec` takes, or an object with a description and parameters around it:

```json
{"description": "Changes the date of a form",
 "params": {"id": {"pattern": "[0-9]{6}", "description": "number of the form"},
            "note": {"required": false}, "password": {"secret": true}},
 "steps": [{"cmd": "fill", "args": ["#id", "$id"]}, {"cmd": "fill", "args": ["#pw", "$password"]}]}
```

Parameters are checked before anything touches the page, and a value is never code. A value that begins with `-` would be read as an option: write `{"cmd": "fill", "args": ["--", "#amount", "$amount"]}`; without the `--` such a run is refused before its first step. `--arg-env` takes a value from an environment variable and keeps it secret: it is in no argument of a process, the output has `(secret)` in its place, and no step of such a run goes through the daemon, which writes requests and results to its log. What a page makes of it, `%20` for a space for example, and a part of it, as in the message about a JavaScript dialog, in a `snapshot`, which shows the first 40 characters of a field, or in an address that a step shortened, are not recognised. Only the steps that `exec` can run in one process take a secret (`fill`, `type`, `js`, `press`, `click`, `storage`), so not `wait` or `snapshot`. Whoever can start `script run`, an MCP client too, can name any environment variable of its process. A `$name` belongs into `args`; in `cmd` the script is refused. Give `--arg-env` the name of the variable without a `$`; with it your shell would put the secret into the command line. The exit code is 1 when a step ended the run. A script presses no native dialog but the one that a step names with `dialog`.

### Tab ownership marker (opt-in)

`--mark-tab` wraps the target tab's title with an invisible zero-width marker so sibling `safari-browser` invocations can detect "I'm working here" via `tab is-marked`. **Advisory, not a lock.**

```bash
# Persist marker across invocations
safari-browser click button.upload --url plaud --mark-tab-persist

# Sibling process probes ownership (exit 0 = marked, 1 = unmarked, 2 = error)
safari-browser tab is-marked --url plaud && echo "tab is busy"

# Explicit cleanup if needed
safari-browser tab unmark --url plaud
```

Marker is hardcoded zero-width characters (no caller-supplied content — security side-channel concern). Default OFF; opt-in only. Page-driven title changes during the operation surface as a stderr warning, no force-restore. The click goes to the tab that was marked; when that tab closes, leaves the pattern of `--url` or loads another page before the click, the command fails and nothing is clicked. v1 wires `ClickCommand` as the reference integration; broader command rollout is v2. See `openspec/specs/tab-ownership-marker/spec.md`.

## Comparison with agent-browser

| Feature | agent-browser | safari-browser |
|---------|--------------|----------------|
| Login state | Fresh each time | **Permanent** |
| User visible | Hidden Chromium | **User's Safari** |
| Bot detection | Detectable | **Real browser** |
| 2FA / SSO | Handle each time | **Already verified** |
| macOS integration | None | **Keychain, iCloud, Extensions** |
| Engine | Playwright / Chromium | Safari + AppleScript |
| Headless | Yes | No |
| Cross-platform | Linux / Windows / macOS | macOS only |
| Network interception | Yes | No |
| Element discovery | CDP accessibility tree | JS DOM scan (snapshot) |
| Parallel sessions | Isolated instances | Shared Safari (multi-tab) |

## Migrating from v2.9 to v3.0

[CHANGELOG.md](CHANGELOG.md) has the whole list under "What you have to change". The
three parts below are the ones that most scripts meet.

### Scripts of `exec`, and pages that do not answer

| Before | Now | Migration |
|---|---|---|
| `exec` ended with 0 although a step had failed. | It ends with 1 (#558), also with `"onError": "continue"`. | Read the JSON and ignore the exit status where a failed step is fine. |
| `$name` in the code of a `js` step or of `wait --js` was put in as it was. | It is a JavaScript string (#286). | `'Title: ' + $title`, `Number($n) + 1`, `$ok === 'true'`. `${raw:name}` for code that the script builds itself. |
| A `js` step in the daemon gave back its last value without `return`. | It answers as the `js` command does (#283). | `return` at the end of code with several statements. |
| `click` and others ended with 0 when the page gave no answer: a selector that is not valid (`a[`), or a page that was loading. | They fail (#569). | Correct the selector, and wait for the page first, for example with `wait --js`. |

### Commands that name their window (#287)

| Before | Now | Migration |
|---|---|---|
| With several windows open, a command without a target used the one in front. | It fails, does nothing, and lists the windows. | Set a preferred profile once (`SAFARI_BROWSER_PROFILE=Work`, or `{"profile": "Work"}` in `~/.config/safari-browser/config.json`; `safari-browser config` shows what is set), or add `--profile`, `--url` or `--window-id` to each command. |
| With several windows open, `open <url>`, with `--new-tab` or without, opened the page in the window in front. | It fails, also when the page is open already. | `open <url> --profile Work`, or `--new-tab --window-id <id>`. `--window-id` alone replaces the page that the window shows. |
| A script means the window in front, whichever it is. | It has to say so. | `--window 1`. With a preferred profile this is the first window of that profile. |
| `open <url> --new-window` opened a window in the profile that Safari picks. | It fails when several windows are open, and with a profile always. | `--new-tab --profile Work`, `--new-window --profile Work --allow-hid` (it comes to the front), or `--new-window --allow-unscoped-window`. |
| `open <url> --new-tab --new-window` opened a window. | It fails with a usage error. | Give one of them. |
| With one window, a command without a target asked Safari only for what it needs. | It asks first which windows there are, and fails when Safari does not answer that, as with a file sheet open. | Name a target. |

### Pages that open in the background (#494)

| Before | Now | Migration |
|---|---|---|
| `open <url>` and `tab new` made the new tab the current one and brought Safari to the front. | They make it behind the current tab, and print `--window-id <id> --tab-in-window <n>`. | `TAB=($(safari-browser open "<url>")) \|\| exit 1`, then `"${TAB[@]}"` on every command for that page, or `--url`. |
| `open <url>`, then `click`, `fill`, `js` … without a target acted on the new page. | For 30 minutes, those that change a page fail and name the flags, `open --replace-tab` and `wait --js` included; those that read say which tab they read. | As above. For the tab in front: `--window 1`. |
| A script read nothing from the stdout of `open`. | It has one line, the flags. | `>/dev/null` where the line is in the way. |
| The page had to be seen, by a person or for a screenshot of the window. | It is a hidden page behind another tab. | `tab focus "${TAB[@]}"` makes it the current tab of its window; `--foreground` brings Safari to the front too. Ask the person first. |
| `upload` took the file dialog when Accessibility was granted. | It goes through JavaScript, up to 10 MB. | `--native` for a larger file, after the person agreed. |

## Migrating from v2.4 to v2.5 (tab-targeting-v2)

Four breaking changes. Each has a simple opt-out for scripts that cannot migrate immediately.

| Old behavior (v2.4) | New behavior (v2.5) | Migration |
|---|---|---|
| `open <url>` navigates the front window's current tab via JavaScript, regardless of whether that URL is already open elsewhere. | `open <url>` focuses the existing tab if any tab's URL exactly matches; otherwise opens a new tab. Cross-window focus uses the spatial interaction gradient; since #494 only with `--foreground`. | Need the navigate-front-tab semantics? Use `safari-browser open --replace-tab <url>`. |
| `js --url plaud "..."` with two matching tabs silently picks the first. | `js --url plaud "..."` with two matching tabs exits with `ambiguousWindowMatch` listing every candidate. | Need silent first-match? Add `--first-match` (emits a stderr warning enumerating all matches and the chosen one). Or target a specific tab: `--window M --tab-in-window N`. |
| `--tab N` aliases `--document N` (global document index). | `--tab N` still works but emits a stderr deprecation warning. It will be removed in a later major version. | Rename to `--document N` for identical semantics, or rewrite as `--window M --tab-in-window N` to address a specific tab within a window. |
| `safari-browser documents` prints one line per Safari window (each window's front tab). | Prints one line per tab across all windows. Format: `[global] <current-marker> w<window>.t<tab>  <url> — <title>`. `--json` adds `window` / `tab_in_window` / `is_current` fields. | Shell parsers counting document lines as "number of windows" must switch to grouping by the `w{N}` prefix or use `--json`. The `--document N` semantic is unchanged — it still targets the Nth tab in enumeration order. |

New flags:

- **`--tab-in-window N`** — requires `--window M`. Targets the Nth tab within the Mth window. Escape hatch for duplicate-URL tabs.
- **`--first-match`** — accepts first `--url` match when multiple tabs match (paired with stderr warning).
- **`--replace-tab`** — on `open`, restores v2.4 navigate-front-tab behavior. Mutually exclusive with `--new-tab` / `--new-window`.

Design rationale lives in `openspec/changes/archive/*-tab-targeting-v2/`. The new `human-emulation` principle is documented alongside `non-interference` in `CLAUDE.md`.

## Development

`make test-background-dialog-harness` runs Safari-free fixture checks.
`make test-background-dialog` is a separate live acceptance test: it checks the
GUI session, selected binary’s UUID and child-process-group behavior before
creating its own nonce fixture. It uses the guarded internal worker to keep
fixture subprocesses contained while exercising the original CLI commands.
Exit 77 means the live check was not performed, including on a locked desktop.
`make test-dialog-listing` extends that fixture with per-window JSON checks for
`documents` and `tabs` before the alert and after it becomes visible. It is
also a separate live test, excluded from `make test-all`.


```bash
make build      # debug build
make install    # release build + install to ~/bin
make test       # run unit tests (24 tests, no Safari needed)
make test-e2e   # run E2E tests (9 tests, requires Safari)
make clean      # remove build artifacts
```

## License

MIT

### Current native dialog acceptance

`make test-current-dialog-harness` runs the pure fixture safety checks.
`make test-current-dialog` exercises an owned localhost confirm while its click
process is still waiting, checks the query latency and one handler execution,
then performs guarded recovery and owned-window cleanup. Exit 77 means no GUI
acceptance was performed. The query itself never activates or dismisses; fixture
setup and cleanup perform those explicit actions.

Native upload acceptance uses owned localhost fixtures and requires an explicit quiet Safari session:

```bash
python3 Tests/native-upload-live.py --live-gui --binary .build/debug/safari-browser --profile "<your profile>"
```

With more than one Safari profile, name yours with `--profile`; without it, the test window opens in the profile of the window in front, which can be another person's. Without `--live-gui`, the harness exits 77 without opening Safari or reading the clipboard. It checks success, cancellation and a short deadline; a chooser that was never observed is a skipped acceptance case. Unknown cancellation or window cleanup is retained for inspection and is never retried automatically. Pure harness checks are part of `make test-all`.
