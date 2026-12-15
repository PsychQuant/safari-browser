#!/usr/bin/env python3
"""Cloud-verify only: put back each earlier ordering (one at a time) and run the
tests meant to catch it. Prints KILLED when those tests fail, SURVIVED otherwise."""
import subprocess, sys

LIVE = 'Sources/SafariBrowser/SelfUpdate/SelfUpdateLive.swift'
UPD = 'Sources/SafariBrowser/SelfUpdate/SelfUpdater.swift'

MUTANTS = [
    ('316-no-shutdown-send', LIVE,
     '_ = try? await DaemonClient.sendRequest(name: name, method: "daemon.shutdown", params: Data("{}".utf8),\n                                                        requestId: 1, timeout: 2.0, socketDir: directory)',
     '_ = directory',
     'SafariBrowserTests.SelfUpdateDaemonStopTests'),
    ('316-poll-inverted', LIVE,
     'if !DaemonServeLoop.isDaemonAlive(socketPath: socket, pidPath: pid) { stopped = true; break }',
     'if DaemonServeLoop.isDaemonAlive(socketPath: socket, pidPath: pid) { stopped = true; break }',
     'SafariBrowserTests.SelfUpdateDaemonStopTests'),
    ('317-default-slice-only', LIVE,
     'let codes = try slices.isEmpty ? [staticCode(candidate)] : slices.map { try staticCode(candidate, architecture: $0) }',
     'let codes = try [staticCode(candidate)]; _ = slices',
     'SafariBrowserTests.SelfUpdateUniversalRuntimeTests'),
    ('319-checksum-after-staging', UPD,
     '''        let actual = SelfUpdateChecksum.sha256Hex(binary)
        guard actual == expected else { throw SelfUpdateError.checksumMismatch(expected: expected, actual: actual) }

        let staged = try Self.stage(binary, in: directory)
        var installed = false
        defer { if !installed { unlink(staged.path) } }
''',
     '''        let staged = try Self.stage(binary, in: directory)
        var installed = false
        defer { if !installed { unlink(staged.path) } }
        let actual = SelfUpdateChecksum.sha256Hex(binary)
        guard actual == expected else { throw SelfUpdateError.checksumMismatch(expected: expected, actual: actual) }
''',
     'SafariBrowserTests.SelfUpdateOrderingTests/testChecksumIsComparedBeforeAnythingIsWritten'),
    ('319-unlink-then-link', UPD,
     '''        let (fd, link) = try temporaryFile(in: directory, prefix: SelfUpdateConstants.backupStagingPrefix)
        close(fd)
        unlink(link)
        guard Darwin.link(target.path, link) == 0 else {''',
     '''        let (fd, link) = try temporaryFile(in: directory, prefix: SelfUpdateConstants.backupStagingPrefix)
        close(fd)
        unlink(link)
        unlink(previous)
        guard Darwin.link(target.path, link) == 0 else {''',
     'SafariBrowserTests.SelfUpdateOrderingTests/testOldPreviousFileSurvivesWhenTheTargetCannotBeLinked'),
    ('319-no-check-validity', LIVE,
     '              SecCodeCheckValidity(running, [], nil) == errSecSuccess,\n',
     '',
     'SafariBrowserTests.SelfUpdateOrderingTests/testAPlainMoveOverARunningBinaryIsRefused'),
]

def run(filt):
    p = subprocess.run(['swift', 'test', '--filter', filt], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    out = p.stdout
    tail = [l for l in out.splitlines() if 'error:' in l or 'Executed' in l or 'passed (' in l or 'failed (' in l]
    return p.returncode, '\n'.join(tail[-25:])

results = []
for name, path, old, new, filt in MUTANTS:
    src = open(path).read()
    if src.count(old) != 1:
        results.append(f'{name}: PATTERN NOT FOUND'); continue
    open(path, 'w').write(src.replace(old, new))
    try:
        code, tail = run(filt)
    finally:
        open(path, 'w').write(src)
    verdict = 'KILLED (tests failed)' if code != 0 else 'SURVIVED (tests passed)'
    print(f'===== mutant {name}: {verdict}\n{tail}\n', flush=True)
    results.append(f'{name}: {verdict}')
print('===== MUTANT SUMMARY'); print('\n'.join(results))
