import AppKit
import ReaderCore

/// A Claude Code session that is open on this Mac. Each one describes itself in a small file, and has an inbox: a socket that only
/// programs of the same person can reach. What is put in there never leaves the Mac through us.
struct ClaudeSession: Decodable {
    let pid: pid_t, cwd: String
    var name: String?, kind: String?, messagingSocketPath: String?, updatedAt: Double?

    /// Replaced in tests.
    static var folder = (ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude") + "/sessions"
    /// Those that still run and take messages.
    static var open: [ClaudeSession] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".json") }.compactMap { file in
            guard let data = FileManager.default.contents(atPath: folder + "/" + file), let s = try? JSONDecoder().decode(ClaudeSession.self, from: data), kill(s.pid, 0) == 0, let inbox = s.messagingSocketPath else { return nil }
            var st = stat()
            // Nobody else may have put it there.
            return lstat(inbox, &st) == 0 && st.st_mode & S_IFMT == S_IFSOCK && st.st_uid == getuid() ? s : nil
        }
    }

    /// Puts a message into an inbox. The session reads it at once, or after the step it is at.
    static func post(_ text: String, to inbox: String) -> Bool {
        struct Line: Encodable { struct Message: Encodable { let role = "user", content: String }; let type = "user", message: Message }
        var at = sockaddr_un()
        at.sun_family = sa_family_t(AF_UNIX)
        guard var line = try? JSONEncoder().encode(Line(message: .init(content: text))), inbox.utf8.count < MemoryLayout.size(ofValue: at.sun_path) else { return false }
        line.append(10)
        withUnsafeMutableBytes(of: &at.sun_path) { $0.copyBytes(from: inbox.utf8) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        if fd < 0 { return false }
        defer { close(fd) }
        // One that hangs must not keep the reader waiting.
        var most = timeval(tv_sec: 3, tv_usec: 0), on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &most, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &most, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        guard withUnsafePointer(to: &at, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, size) } }) == 0 else { return false }
        return line.withUnsafeBytes { all in
            var sent = 0
            while sent < all.count { let n = write(fd, all.baseAddress! + sent, all.count - sent); if n <= 0 { return false }; sent += n }
            return true
        }
    }
}
