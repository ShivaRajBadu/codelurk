import Foundation
import ReaderCore

/// Starts of the app that ended without a word, as after a crash. After two in a row, the next one is careful: it looks for a
/// new version before anything else, and leaves the folders closed. Otherwise a mistake of ours could keep people from ever
/// getting the version that repairs it.
enum Starts {
    /// Replaced in checks.
    static var file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("CodeLurk/starts").path
    /// So many make the next one careful.
    static let limit = 2
    /// How many ended that way right before this one, and how many of these within a minute.
    private(set) static var bad = 0, early = 0

    /// The first thing that the app does. There can be more than one app on a Mac, so each start says which one it was.
    static func begin(_ app: URL = Bundle.main.bundleURL.resolvingSymlinksInPath()) {
        let lines = ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n").map { $0.split(separator: " ", maxSplits: 2).map(String.init) }
        var ended: [pid_t] = [], ran = Set<pid_t>()
        for l in lines where l.count == 3 && l[2] == app.path {
            guard let pid = pid_t(l[0]), kill(pid, 0) != 0, errno == ESRCH else { continue }
            if l[1] == "ran" { ran.insert(pid) } else { ended.append(pid) }
        }
        (bad, early) = (ended.count, ended.reversed().prefix { !ran.contains($0) }.count)
        if lines.count > 100 { unlink(file) } // Someone never quits it as usual.
        add("began", app)
    }
    /// It has run for a minute. If it crashes now, the folders that are open aren't to blame.
    static func ran(_ app: URL = Bundle.main.bundleURL.resolvingSymlinksInPath()) { add("ran", app) }
    /// It quits as usual, or another version takes over. So all is well.
    static func end() { unlink(file) }

    /// Only adds to the file, so two starts in the same moment don't lose each other.
    private static func add(_ word: String, _ app: URL) {
        try? FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(file, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o600), line = Array("\(getpid()) \(word) \(app.path)\n".utf8)
        if fd >= 0 { write(fd, line, line.count); close(fd) }
    }
}
