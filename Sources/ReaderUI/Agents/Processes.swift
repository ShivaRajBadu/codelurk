import AppKit

/// Programs that are running on this Mac, as the system lists them. Reading that needs no permission.
enum Processes {
    static var all: [pid_t] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return Array(pids.prefix(max(0, count)))
    }
    static func info(_ pid: pid_t) -> proc_bsdinfo? {
        var i = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size ? i : nil
    }
    /// The folder a program is in.
    static func folder(_ pid: pid_t) -> String? {
        var i = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &i, size) == size else { return nil }
        return withUnsafeBytes(of: &i.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
    /// What was typed to start it. Only for programs of the same person.
    static func words(_ pid: pid_t) -> [String] {
        var name = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return [] }
        // How many there are, then the path of the program, some zeros, and the words with a zero after each.
        let count = Int(bytes[0]) | Int(bytes[1]) << 8
        var rest = bytes[4..<size].drop { $0 != 0 }.drop { $0 == 0 }, out: [String] = []
        while out.count < count, let end = rest.firstIndex(of: 0) { out.append(String(decoding: rest[..<end], as: UTF8.self)); rest = rest[(end + 1)...] }
        return out
    }
    /// What people call a program. Many are a script that something else runs.
    static func name(_ words: [String]) -> String {
        func last(_ path: String) -> String { String(path.split(separator: "/").last ?? "") }
        let first = last(words.first ?? "")
        guard ["node", "bun", "deno"].contains(first) || first.lowercased().hasPrefix("python") else { return first }
        let script = last(words.dropFirst().first { !$0.hasPrefix("-") } ?? "")
        return script.split(separator: ".").first.map(String.init) ?? first
    }
    /// Also of programs of the system, which say little else. One of them is between a terminal and what runs in it.
    private static func parent(_ pid: pid_t) -> pid_t? {
        var i = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        return proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &i, size) == size && i.pbsi_ppid > 1 ? pid_t(i.pbsi_ppid) : nil
    }
    /// The app that a program runs in, such as a terminal.
    static func app(around pid: pid_t) -> NSRunningApplication? {
        var p = pid
        for _ in 0..<20 {
            if let a = NSRunningApplication(processIdentifier: p), a.activationPolicy == .regular { return a }
            guard let next = parent(p) else { return nil }
            p = next
        }
        return nil
    }
}
