#if os(Linux)
import Foundation
import Glibc

/// The parts of inotify that are used here. Not all of them are visible from Swift.
private enum Notice {
    static let modify: UInt32 = 0x2, attributes: UInt32 = 0x4, written: UInt32 = 0x8, movedFrom: UInt32 = 0x40, movedTo: UInt32 = 0x80
    static let create: UInt32 = 0x100, delete: UInt32 = 0x200, deletedSelf: UInt32 = 0x400, movedSelf: UInt32 = 0x800
    static let overflow: UInt32 = 0x4000, ignored: UInt32 = 0x8000, onlyFolders: UInt32 = 0x100_0000, noLinks: UInt32 = 0x200_0000, isFolder: UInt32 = 0x4000_0000

    /// Everything that is waiting to be read: which watch, what happened, and the name inside the watched folder.
    static func read(_ fd: Int32) -> [(watch: Int32, what: UInt32, name: String)] {
        var out: [(watch: Int32, what: UInt32, name: String)] = [], buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = Glibc.read(fd, &buffer, buffer.count)
            if n <= 0 { return out }
            buffer.withUnsafeBytes { b in
                var at = 0
                while at + 16 <= n {
                    let length = Int(b.loadUnaligned(fromByteOffset: at + 12, as: UInt32.self))
                    let name = String(decoding: b[(at + 16)..<(at + 16 + length)].prefix { $0 != 0 }, as: UTF8.self)
                    out.append((b.loadUnaligned(fromByteOffset: at, as: Int32.self), b.loadUnaligned(fromByteOffset: at + 4, as: UInt32.self), name))
                    at += 16 + length
                }
            }
        }
    }
}

/// Reports what happens inside some folders. Linux watches each folder by itself, so every one inside has to be added.
final class FolderWatcher {
    private let fd: Int32, queue: DispatchQueue, source: DispatchSourceRead
    private var paths: [Int32: String] = [:], watches: [String: Int32] = [:]
    private var roots: Set<String>
    private var order: [String] = [], waiting: [String: FileEvent] = [:]
    /// The system allows only so many. The rest of the folders aren't watched.
    private(set) var isIncomplete = false
    private let onEvents: ([(path: String, what: FileEvent)]) -> Void

    init?(_ folders: [String], on queue: DispatchQueue, _ onEvents: @escaping ([(path: String, what: FileEvent)]) -> Void) {
        fd = inotify_init1(Int32(O_NONBLOCK | O_CLOEXEC))
        if fd < 0 { return nil }
        self.queue = queue
        self.onEvents = onEvents
        roots = Set(folders)
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let fd = fd
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in self?.read() }
        for f in folders { add(f) }
        source.resume()
    }

    /// Adding a folder again does no harm.
    func add(_ folder: String) {
        let w = inotify_add_watch(fd, folder, Notice.modify | Notice.attributes | Notice.written | Notice.movedFrom | Notice.movedTo | Notice.create | Notice.delete
            | Notice.deletedSelf | Notice.movedSelf | Notice.onlyFolders | Notice.noLinks)
        if w < 0 { if errno == ENOSPC { isIncomplete = true }; return }
        if let old = paths[w], old != folder { watches[old] = nil }
        paths[w] = folder
        watches[folder] = w
    }

    private func forget(_ folder: String) {
        for (path, w) in watches where path == folder || path.hasPrefix(folder + "/") {
            inotify_rm_watch(fd, w)
            watches[path] = nil
            paths[w] = nil
        }
    }

    private func read() {
        for (watch, what, name) in Notice.read(fd) {
            if what & Notice.overflow != 0 { for r in roots { note(r, .lookInside) }; continue }
            guard let folder = paths[watch] else { continue }
            if what & Notice.ignored != 0 { paths[watch] = nil; if watches[folder] == watch { watches[folder] = nil }; continue }
            if what & (Notice.deletedSelf | Notice.movedSelf) != 0 { if roots.contains(folder) { note(folder, .rootChanged) }; continue }
            if name.isEmpty { if what & Notice.attributes != 0, roots.contains(folder) { note(folder, []) }; continue }
            let path = folder == "/" ? "/" + name : folder + "/" + name
            var e: FileEvent = what & Notice.isFolder != 0 ? .isFolder : []
            if what & Notice.create != 0 { e.insert(.created) }
            if what & Notice.delete != 0 { e.insert(.removed) }
            if what & (Notice.movedFrom | Notice.movedTo) != 0 { e.insert(.renamed) }
            // Its watches would go on reporting the old path.
            if e.contains([.isFolder, .renamed]), what & Notice.movedFrom != 0 { forget(path) }
            note(path, e)
        }
    }

    /// Collects for a moment, since one save is several events.
    private func note(_ path: String, _ e: FileEvent) {
        if waiting.isEmpty { queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.report() } }
        if waiting[path] == nil { order.append(path) }
        waiting[path, default: []].formUnion(e)
    }
    private func report() {
        let all = order.map { (path: $0, what: waiting[$0]!) }
        order = []
        waiting = [:]
        if !all.isEmpty, !source.isCancelled { onEvents(all) }
    }

    /// Call this on the queue.
    func stop() { source.cancel() }
}

/// Watches one file, whatever else is going on.
final class FileWatcher {
    private let source: DispatchSourceRead

    /// Nil if there is no ordinary file. `onChange` gets true if the file is no longer the one at this path.
    init?(_ path: String, on queue: DispatchQueue, _ onChange: @escaping (_ me: FileWatcher, _ isGone: Bool) -> Void) {
        var st = stat()
        guard stat(path, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { return nil }
        let fd = inotify_init1(Int32(O_NONBLOCK | O_CLOEXEC))
        if fd < 0 { return nil }
        // While something has a deleted file open, only its number of names changes.
        if inotify_add_watch(fd, path, Notice.modify | Notice.written | Notice.attributes | Notice.deletedSelf | Notice.movedSelf) < 0 { close(fd); return nil }
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            let all = Notice.read(fd)
            if let self, !all.isEmpty { onChange(self, all.contains { $0.what & (Notice.deletedSelf | Notice.movedSelf | Notice.attributes | Notice.ignored) != 0 }) }
        }
        source.resume()
    }
    func stop() { source.cancel() }
    deinit { source.cancel() }
}

enum System {
    static let gitPlaces = ["/usr/bin/git", "/usr/local/bin/git", "/bin/git", "/home/linuxbrew/.linuxbrew/bin/git", "/run/current-system/sw/bin/git"]

    /// A copy that takes no room. Some file systems can do that, such as Btrfs and XFS, but only for files.
    static func clone(_ from: String, _ to: String) -> Bool { copy(from, to) { ioctl($1, 0x4004_9409, $0) == 0 } }

    /// A real copy of a file, with its date.
    static func copy(_ from: String, _ to: String) -> Bool {
        copy(from, to) { from, to in
            var buffer = [UInt8](repeating: 0, count: 131_072)
            while true {
                let n = read(from, &buffer, buffer.count)
                if n == 0 { return true }
                if n < 0 { return false }
                var done = 0
                while done < n {
                    let w = buffer.withUnsafeBytes { write(to, $0.baseAddress! + done, n - done) }
                    if w <= 0 { return false }
                    done += w
                }
            }
        }
    }

    private static func copy(_ from: String, _ to: String, _ fill: (Int32, Int32) -> Bool) -> Bool {
        var st = stat()
        let a = open(from, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        if a < 0 { return false }
        defer { close(a) }
        guard fstat(a, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { return false }
        let b = open(to, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        if b < 0 { return false }
        let times = [st.st_atim, st.st_mtim], isDone = fill(a, b) && futimens(b, times) == 0
        close(b)
        if !isDone { unlink(to) }
        return isDone
    }

    /// Capitals always count here, so what exists is written the way it was asked for.
    static func spelling(_ path: String, last count: Int) -> String? {
        var st = stat()
        return lstat(path, &st) == 0 ? String(path.suffix(count)) : nil
    }

    /// Writing to a program that stopped reading would otherwise end the app.
    static func allowBrokenPipe(_ fd: Int32) { _ = ignoresBrokenPipes }
    private static let ignoresBrokenPipes: Void = { signal(SIGPIPE, SIG_IGN) }()
}

extension stat { var modified: timespec { st_mtim } }
#endif
