// Reads what AI agents did between two times: Claude Code and Codex session logs on this Mac,
// plus git commits in the folders they worked in. Read only, nothing leaves the machine.
import Foundation

struct ProjectWork {
    var name: String; var path: String
    var agents: Set<String> = []; var actions = 0; var edits = 0; var commands = 0; var commits: [String] = []
}
struct NightReport {
    var start: Date; var end: Date; var projects: [ProjectWork]
    var actions: Int { projects.reduce(0) { $0 + $1.actions } }
    var edits: Int { projects.reduce(0) { $0 + $1.edits } }
    var commits: Int { projects.reduce(0) { $0 + $1.commits.count } }
    var slept: String {
        let m = Int(end.timeIntervalSince(start) / 60)
        return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }
    func detail(_ p: ProjectWork) -> String {
        var parts = [p.agents.sorted().joined(separator: " and "), "\(p.actions) steps"]
        if p.edits > 0 { parts.append(p.edits == 1 ? "1 file edit" : "\(p.edits) file edits") }
        if !p.commits.isEmpty { parts.append(p.commits.count == 1 ? "1 commit" : "\(p.commits.count) commits") }
        return parts.joined(separator: " · ")
    }
}

enum NightReader {
    static let isoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    static let iso = ISO8601DateFormatter()
    static func date(_ s: Any?) -> Date? { guard let s = s as? String else { return nil }; return isoFrac.date(from: s) ?? iso.date(from: s) }

    static func files(under root: URL, since: Date) -> [URL] {
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        var out: [URL] = []
        for case let u as URL in en where u.pathExtension == "jsonl" {
            if let d = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d >= since { out.append(u) }
        }
        return out
    }
    /// Lines of a log that contain any of the needles, found with memchr/memmem on the mapped file (fast on big logs).
    static func lines(_ u: URL, containing needles: [String]) -> [Data] {
        guard let data = try? Data(contentsOf: u, options: .alwaysMapped) else { return [] }
        let ns = needles.map { Array($0.utf8) }
        var out: [Data] = []
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            var start = 0; let n = raw.count
            while start < n {
                let nl = memchr(base + start, 10, n - start)
                let end = nl.map { UnsafeRawPointer($0) - base } ?? n
                let len = end - start
                if len > 0, ns.contains(where: { nd in nd.withUnsafeBytes { memmem(base + start, len, $0.baseAddress, nd.count) != nil } }) {
                    out.append(Data(bytes: base + start, count: len))
                }
                start = end + 1
            }
        }
        return out
    }
    static func json(_ line: Data) -> [String: Any]? { try? JSONSerialization.jsonObject(with: line) as? [String: Any] }

    @discardableResult static func git(_ args: [String]) -> String {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : ""
    }
    /// A friendly name for a folder: the repo name, the vault project, or the folder.
    static func name(for path: String) -> String {
        if path == NSHomeDirectory() { return "Home folder" }
        if let r = path.range(of: "/1. Projects/") { return String(path[r.upperBound...].split(separator: "/").first ?? "") }
        return (path as NSString).lastPathComponent
    }

    static func read(from start: Date, to end: Date) -> NightReport {
        var byFolder: [String: ProjectWork] = [:]
        func bump(_ cwd: String, _ agent: String, _ f: (inout ProjectWork) -> Void) {
            if cwd.contains("/.claude") || cwd.contains("/.codex") { return }   // agent housekeeping, not your projects
            var w = byFolder[cwd] ?? ProjectWork(name: name(for: cwd), path: cwd)
            w.agents.insert(agent); f(&w); byFolder[cwd] = w
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        for u in files(under: home.appendingPathComponent(".claude/projects"), since: start) {
            for line in lines(u, containing: ["\"tool_use\""]) {
                guard let d = json(line), d["type"] as? String == "assistant", let t = date(d["timestamp"]), t >= start, t <= end,
                      let cwd = d["cwd"] as? String, let msg = d["message"] as? [String: Any], let content = msg["content"] as? [[String: Any]] else { continue }
                for c in content where c["type"] as? String == "tool_use" {
                    let tool = c["name"] as? String ?? ""
                    bump(cwd, "Claude Code") { w in
                        w.actions += 1
                        if ["Edit", "Write", "MultiEdit", "NotebookEdit"].contains(tool) { w.edits += 1 } else if tool == "Bash" { w.commands += 1 }
                    }
                }
            }
        }
        for u in files(under: home.appendingPathComponent(".codex/sessions"), since: start) {
            var cwd: String?
            for line in lines(u, containing: ["\"cwd\"", "_call\""]) {
                guard let d = json(line), let p = d["payload"] as? [String: Any] else { continue }
                let type = d["type"] as? String
                if type == "session_meta" || type == "turn_context", let c = p["cwd"] as? String { cwd = c }
                guard type == "response_item", let pt = p["type"] as? String, pt == "custom_tool_call" || pt == "function_call",
                      let t = date(d["timestamp"]), t >= start, t <= end, let cwd else { continue }
                let tool = p["name"] as? String ?? "", input = (p["input"] as? String) ?? (p["arguments"] as? String) ?? ""
                if tool == "wait" { continue }
                bump(cwd, "Codex") { w in
                    w.actions += 1
                    if tool == "apply_patch" || input.contains("apply_patch") || input.contains("*** Begin Patch") { w.edits += 1 } else { w.commands += 1 }
                }
            }
        }
        // Fold folders into their git repo, then add the commits made during the night.
        var byRepo: [String: ProjectWork] = [:]
        for (cwd, w) in byFolder {
            let top = git(["-C", cwd, "rev-parse", "--show-toplevel"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let key = top.isEmpty ? cwd : top
            var r = byRepo[key] ?? ProjectWork(name: name(for: key), path: key)
            r.agents.formUnion(w.agents); r.actions += w.actions; r.edits += w.edits; r.commands += w.commands
            byRepo[key] = r
        }
        var seenCommits = Set<Substring>()
        for key in byRepo.keys.sorted(by: { byRepo[$0]!.actions > byRepo[$1]!.actions }) where FileManager.default.fileExists(atPath: key + "/.git") {
            let out = git(["-C", key, "log", "--all", "--since=@\(Int(start.timeIntervalSince1970))", "--until=@\(Int(end.timeIntervalSince1970))", "--format=%H %s"])
            for line in out.split(separator: "\n") {
                let hash = line.prefix(40)
                if seenCommits.insert(hash).inserted { byRepo[key]!.commits.append(String(line.dropFirst(41))) }
            }
        }
        // Same display name from two folders (say a repo and its worktree): show once.
        var byName: [String: ProjectWork] = [:]
        for r in byRepo.values {
            var m = byName[r.name] ?? ProjectWork(name: r.name, path: r.path)
            m.agents.formUnion(r.agents); m.actions += r.actions; m.edits += r.edits; m.commands += r.commands; m.commits += r.commits
            byName[r.name] = m
        }
        return NightReport(start: start, end: end, projects: byName.values.filter { $0.actions > 0 || !$0.commits.isEmpty }.sorted { $0.actions > $1.actions })
    }
}
