import Foundation

/// Where the copies of a folder's files stay when the app closes, so that it still knows next time what was read.
///
/// The copies share their room with the files themselves, until those change or go. So they hold on to very little, but
/// nobody should wonder where their space went: large files aren't kept, there is a limit for each folder, and what wasn't
/// opened for a month goes.
final class FolderMemory {
    /// Larger files are only remembered by their size and date. Checks set lower limits.
    static var maxFile: off_t = 2_000_000, maxFolder: off_t = 200_000_000
    static let maxFolders = 20, maxAge = 30 * 86_400.0
    /// Nil keeps nothing, as in tests.
    static var place: String?
    static let usualPlace = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("CodeLurk/folders").path

    /// What isn't in the copies themselves.
    struct State: Codable {
        /// Raised when older versions of the app would get it wrong.
        var format = 1
        let root: String
        /// Whether there were more files than can be known one by one. The others have changed if their date is later than `since`.
        let isPartial: Bool, since: Double
        /// Files without a copy.
        let stamps: [String: Stamp]
    }

    let root: String, path: String
    private let lock: Int32
    /// Those that this app is just closing. Who opens one of them again waits for that.
    private static var closing: Set<String> = []
    private static let guarding = NSLock()
    static func isClosing(_ root: String, _ now: Bool) {
        guarding.lock(); defer { guarding.unlock() }
        if now { closing.insert(root) } else { closing.remove(root) }
    }

    /// Nil if another copy of the app has this folder open.
    init?(_ root: String) {
        guard let place = Self.place else { return nil }
        self.root = root
        path = place + "/" + Self.name(root)
        // What is still being removed from the last time can stay. Without its list, that stops, and lets go of the folder.
        var isClosing = false
        for i in 0..<1000 {
            if unlink(path + "/heavy") == 0 { isClosing = true }
            Self.makeFolder(path)
            if let l = Self.lock(path) {
                lock = l
                unlink(path + "/heavy")
                return
            }
            Self.guarding.lock(); if Self.closing.contains(root) { isClosing = true }; Self.guarding.unlock()
            if i >= 25, !isClosing { break }
            usleep(20_000)
        }
        return nil
    }
    deinit { close(lock) }

    private static func makeFolder(_ path: String) { try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    /// Whether someone else has it just now.
    static func isInUse(_ root: String) -> Bool {
        guard let place else { return false }
        let fd = open(place + "/" + name(root), O_RDONLY | O_CLOEXEC | O_DIRECTORY)
        if fd < 0 { return false }
        defer { close(fd) }
        return flock(fd, LOCK_EX | LOCK_NB) != 0 && errno == EWOULDBLOCK
    }
    /// Ends with the app, whatever happens to it.
    private static func lock(_ path: String) -> Int32? {
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_DIRECTORY)
        if fd < 0 { return nil }
        var here = stat(), mine = stat()
        // Someone may have thrown it away while it was being locked.
        if flock(fd, LOCK_EX | LOCK_NB) == 0, fstat(fd, &mine) == 0, stat(path, &here) == 0, here.st_ino == mine.st_ino { return fd }
        close(fd)
        return nil
    }
    /// The end of the path, so that people can tell what it is, and a number that stays the same for the whole path.
    static func name(_ root: String) -> String {
        let number = root.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return String(root.split(separator: "/").last?.prefix(40) ?? "disk") + "-" + String(number, radix: 16)
    }

    private var stateFile: String { path + "/state.json" }
    /// What was saved. Without it the copies are not to be trusted: the app may have been stopped while it made them.
    func load() -> State? {
        guard let data = FileManager.default.contents(atPath: stateFile), let s = try? JSONDecoder().decode(State.self, from: data), s.format == 1, s.root == root else { return nil }
        return s
    }
    @discardableResult
    func save(isPartial: Bool, since: Double, stamps: [String: Stamp]) -> Bool {
        guard let data = try? JSONEncoder().encode(State(root: root, isPartial: isPartial, since: since, stamps: stamps)) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: stateFile), options: .atomic)) != nil
    }
    /// The month starts again each time the folder is opened.
    func renew() { utimes(stateFile, nil) }

    /// Removes copies in a process of its own. It has the lock until it is done, so nobody makes new ones in the meantime. Whoever
    /// wants to open the folder takes the list away, and then it stops. What is left by then is still good.
    func remove(_ files: [String]) {
        let list = path + "/heavy"
        guard FileManager.default.createFile(atPath: list, contents: Data(files.map { $0 + "\0" }.joined().utf8)) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", #"xargs -0 -n 500 /bin/sh -c '[ -e "$0" ] || exit 255; exec rm -f -- "$@"' "$1" < "$1"; rm -f -- "$1""#, "sh", list]
        p.standardInput = FileHandle(fileDescriptor: lock)
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
    /// Starts from nothing.
    func clear() {
        unlink(stateFile) // First, so that what is left is never taken for the whole.
        for name in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] { Workspace.putAway(path + "/" + name) }
    }

    /// Forgets folders that are gone, that nobody opened for a month, or that are too many. Those in use stay.
    static func clean(now: Date = Date(), all: Bool = false) {
        guard let place else { return }
        var kept: [(path: String, date: Date)] = []
        for name in (try? FileManager.default.contentsOfDirectory(atPath: place)) ?? [] {
            let path = place + "/" + name, state = path + "/state.json"
            let date = (try? FileManager.default.attributesOfItem(atPath: state))?[.modificationDate] as? Date
            let root = FileManager.default.contents(atPath: state).flatMap { try? JSONDecoder().decode(State.self, from: $0) }?.root
            if !all, let date, let root, now.timeIntervalSince(date) < maxAge, mayBeThere(root) { kept.append((path, date)) } else { forget(path) }
        }
        for old in kept.sorted(by: { $0.date > $1.date }).dropFirst(maxFolders) { forget(old.path) }
    }
    /// A disk that isn't connected now may be back tomorrow. And looking into some places makes the system ask the person for
    /// permission, which must not happen just to clean up.
    private static func mayBeThere(_ root: String) -> Bool {
        let home = NSHomeDirectory() + "/"
        if ["/Volumes/", "/media/", "/mnt/", "/run/media/"].contains(where: root.hasPrefix) || ["Documents", "Desktop", "Downloads", "Library"].contains(where: { root.hasPrefix(home + $0) }) { return true }
        var st = stat()
        return lstat(root, &st) == 0 || ![ENOENT, ENOTDIR].contains(errno)
    }
    private static func forget(_ path: String) {
        // Copies that are still being removed from the last time hold the lock. Without their list, that stops.
        let isClosing = unlink(path + "/heavy") == 0
        for _ in 0..<(isClosing ? 250 : 1) {
            if let fd = lock(path) {
                Workspace.putAway(path)
                close(fd)
                return
            }
            usleep(20_000)
        }
    }
}

/// The size and date of a file. A changed file has another one.
struct Stamp: Hashable, Codable {
    let size: off_t, seconds: Int, nanoseconds: Int
    init(_ s: stat) { size = s.st_size; seconds = s.modified.tv_sec; nanoseconds = s.modified.tv_nsec }
    /// Never equal to a real file.
    static let unknown: Stamp = { var s = stat(); s.st_size = -1; return Stamp(s) }()
}
