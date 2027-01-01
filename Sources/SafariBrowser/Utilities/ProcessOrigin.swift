import Darwin
import Foundation
import Security

/// #402: what `setup --check` says about the process it checked. macOS answers a permission check for the process it
/// holds responsible, usually the app a run was started from, so two runs of one binary can get two answers. The chain
/// of processes that started this one tells the runs apart. Names and process ids only: the arguments of a process can
/// hold what nobody wants in a bug report.
enum ProcessOrigin {
    struct Process: Equatable {
        let id: pid_t
        let name: String
        let parent: pid_t
    }

    /// This process first, then the one that started it, and so on, as far as macOS tells.
    static func chain(from start: pid_t = getpid(), read: (pid_t) -> Process? = ProcessOrigin.process) -> [Process] {
        var chain: [Process] = [], next = start
        while next > 0, chain.count < 32, !chain.contains(where: { $0.id == next }), let process = read(next) {
            chain.append(process)
            next = process.parent
        }
        return chain
    }

    static func process(_ id: pid_t) -> Process? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(id, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
        // The path has the whole name; the short record cuts it at 15 bytes.
        let short = withUnsafeBytes(of: info.pbsi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return Process(id: id, name: path(id).map { ($0 as NSString).lastPathComponent } ?? short, parent: pid_t(bitPattern: info.pbsi_ppid))
    }

    static func path(_ id: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = Int(proc_pidpath(id, &buffer, UInt32(buffer.count)))
        return length > 0 ? String(decoding: buffer[..<length], as: UTF8.self) : nil
    }

    /// The identity macOS knows the running code by.
    struct Signature: Equatable {
        let identifier: String?
        let team: String?
        let isAdHoc: Bool
        let codeHash: String?
    }

    static func signature() -> Signature? {
        var code: SecCode?, onDisk: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &onDisk) == errSecSuccess, let onDisk else { return nil }
        return signature(of: onDisk)
    }

    static func signature(of onDisk: SecStaticCode) -> Signature? {
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(onDisk, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let information = information as? [String: Any], let hash = information[kSecCodeInfoUnique as String] as? Data else { return nil }
        let flags = (information[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        return Signature(identifier: information[kSecCodeInfoIdentifier as String] as? String,
                         team: information[kSecCodeInfoTeamIdentifier as String] as? String,
                         isAdHoc: flags & 0x2 != 0,  // kSecCodeSignatureAdhoc
                         codeHash: hash.map { String(format: "%02x", $0) }.joined())
    }

    static func report(signature: Signature?, chain: [Process]) -> String {
        func t(_ text: String) -> String { TerminalText.escaped(text) }
        var lines = ["Signature of this binary:"]
        if let signature {
            let hash = signature.codeHash ?? "unknown"
            if signature.isAdHoc {
                lines.append("  ad hoc, code hash \(hash) — another build has another hash, so a permission given to this one may not cover it")
            } else {
                lines.append("  team \(t(signature.team ?? "unknown")), identifier \(t(signature.identifier ?? "unknown")), code hash \(hash)")
            }
        } else {
            lines.append("  none that could be read")
        }
        lines += ["", "Started by (process id), nearest first:"]
        lines += chain.enumerated().map { "  \(t($1.name)) (\($1.id))\($0 == 0 ? " — this process" : "")" }
        if chain.last?.id != 1 { lines.append("  … macOS does not tell the rest") }
        if chain.count == 2, chain[1].id == 1 {
            lines.append("  … launchd takes over a process whose starter has ended, so what started this one may be missing here")
        }
        lines += ["  macOS decides a permission for the process it holds responsible, usually the app the run was started from.",
                  "  When two runs answer differently, compare both lists: the build or the way they were started can be the reason."]
        return lines.joined(separator: "\n")
    }
}
