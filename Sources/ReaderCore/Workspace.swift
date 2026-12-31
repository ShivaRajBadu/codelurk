import CoreServices
import Foundation

public struct Change: Equatable {
    public enum Kind { case added, modified, deleted }
    public let kind: Kind
    public let date: Date
    /// Where the file was before it was renamed or moved.
    public var movedFrom: String?
    /// What to show, when git made the list. Without a later version, that is the file on disk.
    var earlier: Stored?, later: Stored?
}

/// Watches a folder and remembers what every file looked like when you last read it.
///
/// "Last read" copies are APFS clones on disk, so they use almost no RAM or space
/// and work without git. All mutable state is confined to `queue`.
public final class Workspace {
    public static let skippedDirectories: Set<String> = [
        ".git", ".hg", ".svn", "node_modules", ".build", "build", "dist", "out", "target", ".next", ".nuxt",
        ".turbo", ".cache", ".venv", "venv", "__pycache__", ".pytest_cache", "Pods", "DerivedData",
        "coverage", ".gradle", ".idea", ".terraform", ".svelte-kit", ".vercel",
    ]
    public static let maxFiles = 100_000
    /// Above this size, compare size and date instead of reading both versions.
    static let maxCompareSize: off_t = 20_000_000
    static let maxCopyBudget = 200_000_000

    public let root: String
    /// Called on the main queue with all unread changes and the folders whose listing may have changed.
    public var onChange: (([String: Change], Set<String>) -> Void)?

    /// Called on the main queue after a commit, checkout, staging or push in the opened folder's repository.
    public var onGitChange: (() -> Void)?

    /// Not a background priority: edits must show up promptly while an agent keeps the machine busy.
    private let queue = DispatchQueue(label: "codelurk.workspace", qos: .userInitiated)
    private let store: String
    private var known: Set<String> = []
    /// `known` by lower case names. Made when needed, and only good for one batch of events.
    private var knownByLower: [String: String]?
    private var ignoreRules: [String: [IgnoreRule]] = [:]
    /// Git worktrees inside this folder, which agents like to make. They repeat every file, so they are left out like `node_modules`.
    private var worktrees: Set<String> = []
    /// Where git keeps this folder's state. Outside the folder itself for a worktree, or for part of a repository.
    private lazy var gitFolder = Git.folder(of: root)
    /// What files without a copy, such as secrets, looked like when they were last read.
    private var stamps: [String: Stamp] = [:]
    private struct Stamp: Hashable {
        let size: off_t, seconds: Int, nanoseconds: Int
        init(_ s: stat) { size = s.st_size; seconds = s.st_mtimespec.tv_sec; nanoseconds = s.st_mtimespec.tv_nsec }
        /// Never equal to a real file.
        static let unknown: Stamp = { var s = stat(); s.st_size = -1; return Stamp(s) }()
    }
    /// Files that were moved are in here twice, as deleted and as new. `moves` says which belong together.
    private var changes: [String: Change] = [:]
    /// New files that may be gone in a moment: many tools save into a file of their own first and then rename it. They are
    /// listed once they have lasted a little.
    private var fresh: [String: Date] = [:]
    private var isFreshCheckPending = false
    private static let settling = 0.3
    /// The old path for each new one.
    private var moves: [String: String] = [:]
    /// The files that were compared last and are not known to have moved, so that nothing is read twice.
    private var compared: [String: Date] = [:]
    /// Comparing many files takes a while, so next to a file that never stops changing it is done a tenth of the time.
    private var compareAgain = Date.distantPast, isCompareDue = false
    private var copied = 0
    private var truncated = false
    private let openedAt = Date().timeIntervalSince1970
    private var stream: FSEventStreamRef?
    private let watchesFolder: Bool
    private var followed: DispatchSourceFileSystemObject?
    private var followedPath: String?
    private var isCheckPending = false
    private let stopLock = NSLock()
    private var stopRequested = false
    /// The file list during the first copy, and anyone waiting for it. Guarded by `stopLock`.
    private var firstList: (files: [String], partial: Bool)?
    private var listWaiters: [([String], Bool) -> Void] = []
    private var isListing = true
    private var isStopping: Bool { stopLock.lock(); defer { stopLock.unlock() }; return stopRequested }

    private static let sessions = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("CodeLurk/sessions").path

    /// - Parameter watchesFolder: False only in tests, to see what works without folder events.
    public init(root path: String, watchesFolder: Bool = true) {
        self.watchesFolder = watchesFolder
        // FSEvents reports real paths, so /tmp must become /private/tmp.
        if let real = realpath(path, nil) { root = String(cString: real); free(real) } else { root = path }
        store = Self.sessions + "/\(getpid())-\(UUID().uuidString)"
    }

    /// Removes copies left behind by a session that crashed.
    public static func removeStaleSessions() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: sessions)) ?? [] {
            guard let pid = pid_t(name.prefix { $0 != "-" }), pid != getpid() else { continue }
            if kill(pid, 0) != 0, errno == ESRCH { discard(sessions + "/" + name) }
        }
    }

    /// Deletes in a separate process, so quitting is instant however many files there are.
    private static func discard(_ path: String) {
        let rm = Process()
        rm.executableURL = URL(fileURLWithPath: "/bin/rm")
        rm.arguments = ["-rf", path]
        rm.standardError = FileHandle.nullDevice
        if (try? rm.run()) == nil { try? FileManager.default.removeItem(atPath: path) }
    }

    public func start(ready: (() -> Void)? = nil) {
        try? FileManager.default.createDirectory(atPath: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if watchesFolder { startWatching() }
        queue.async { [self] in
            let scan = scan("")
            truncated = scan.truncated
            known = Set(scan.files)
            publishFirstList(scan)
            keepCopies(scan)
            stopLock.lock(); firstList = nil; stopLock.unlock()
            if isStopping { return }
            if let ready { DispatchQueue.main.async(execute: ready) }
        }
    }

    /// Runs on `queue` so it can never race an event callback. Pass wait when quitting.
    public func stop(wait: Bool = false) {
        stopLock.lock(); stopRequested = true; stopLock.unlock()
        let work = { [self] in
            if let stream {
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
            }
            stream = nil
            followed?.cancel()
            followed = nil
            followedPath = nil
            Self.discard(store)
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    // MARK: Reading

    /// The second value is true when the folder has more files than can be tracked.
    public func files(_ completion: @escaping ([String], Bool) -> Void) {
        // The first copy of a huge folder keeps `queue` busy, but its list is ready long before that.
        stopLock.lock()
        let early = firstList, waiting = isListing
        if waiting { listWaiters.append(completion) }
        stopLock.unlock()
        if waiting { return }
        if let early { DispatchQueue.main.async { completion(early.files, early.partial) }; return }
        queue.async { [self] in
            var all = known
            for (path, c) in changes where !isUnsettled(path) { if c.kind == .deleted { all.remove(path) } else { all.insert(path) } }
            let sorted = all.sorted(), partial = truncated
            DispatchQueue.main.async { completion(sorted, partial) }
        }
    }

    private func publishFirstList(_ scan: Scan) {
        let list = (files: scan.files.sorted(), partial: scan.truncated)
        stopLock.lock()
        firstList = list
        isListing = false
        let waiters = listWaiters
        listWaiters = []
        stopLock.unlock()
        DispatchQueue.main.async { for w in waiters { w(list.files, list.partial) } }
    }

    public enum Baseline { case content(Data), newFile, unavailable }

    public func baseline(_ rel: String, _ completion: @escaping (Baseline) -> Void) {
        queue.async { [self] in
            var st = stat()
            let copy = copyPath(moves[rel] ?? rel)
            if lstat(copy, &st) == 0, st.st_size > Self.maxCompareSize { completion(.unavailable); return } // Too large to compare, so don't fill the memory with it.
            if let d = FileManager.default.contents(atPath: copy) { completion(.content(d)) }
            else { completion(changes[rel]?.kind == .added ? .newFile : .unavailable) }
        }
    }

    /// Marks exactly what was on screen as read, so an edit that lands meanwhile still shows up.
    public func markRead(_ rel: String, shown: Data?) {
        queue.async { [self] in
            forgetOldPath(of: rel)
            removeCopy(rel)
            if let shown {
                known.insert(rel)
                if !isSecret(rel) { makeParent(rel) }
                if isSecret(rel) || !FileManager.default.createFile(atPath: copyPath(rel), contents: shown, attributes: [.posixPermissions: 0o600]) {
                    var st = stat()
                    let path = root + "/" + rel
                    stamps[rel] = lstat(path, &st) == 0 && FileManager.default.contents(atPath: path) == shown ? Stamp(st) : .unknown
                }
            } else { known.remove(rel) }
            changes[rel] = nil
            evaluate(rel)
            publish([])
        }
    }

    /// Gives the version that was last read, and keeps what comes back in its place. Nil changes nothing.
    func replaceCopy(of rel: String, _ body: @escaping (Data?) -> Data?) {
        queue.async { [self] in
            var st = stat()
            let isUsable = lstat(copyPath(rel), &st) == 0 && st.st_size <= Self.maxCompareSize && changes[rel] != nil && moves[rel] == nil
            guard let new = body(isUsable ? FileManager.default.contents(atPath: copyPath(rel)) : nil) else { return }
            removeCopy(rel)
            FileManager.default.createFile(atPath: copyPath(rel), contents: new, attributes: [.posixPermissions: 0o600])
            evaluate(rel)
            publish([])
        }
    }

    /// For files that are not displayed (too large, for example): whatever is on disk counts as read.
    public func markReadFromDisk(_ rel: String) {
        queue.async { [self] in forgetOldPath(of: rel); acceptDisk(rel); publish([]) }
    }

    /// A moved file is read as a whole: it is here now, and no longer there. A new file at the old path is still unread.
    private func forgetOldPath(of rel: String) {
        guard let old = moves[rel] else { return }
        removeCopy(old)
        known.remove(old)
        stamps[old] = nil
        changes[old] = nil
        evaluate(old)
    }

    public func markAllRead() {
        queue.async { [self] in
            for rel in Array(changes.keys) where !isUnsettled(rel) { acceptDisk(rel) } // Only what could be seen.
            publish([])
        }
    }

    private func acceptDisk(_ rel: String) {
        removeCopy(rel)
        var st = stat()
        if lstat(root + "/" + rel, &st) == 0 { known.insert(rel); makeParent(rel); keepCopy(rel) } else { known.remove(rel) }
        changes[rel] = nil
    }

    // MARK: Copies

    /// Copies mirror the folder's own layout.
    private func copyPath(_ rel: String) -> String { store + "/files" + (rel.isEmpty ? "" : "/" + rel) }

    private func isSecret(_ rel: String) -> Bool { Self.isSecret(rel) }

    /// Files that usually hold passwords or keys.
    public static func isSecret(_ rel: String) -> Bool {
        let name = (rel as NSString).lastPathComponent.lowercased()
        return name.hasPrefix(".env") || [".pem", ".key", ".p12", ".pfx"].contains { name.hasSuffix($0) }
    }

    private func makeParent(_ rel: String) {
        try? FileManager.default.createDirectory(atPath: (copyPath(rel) as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func keepCopy(_ rel: String) {
        let src = root + "/" + rel, dst = copyPath(rel)
        var st = stat()
        guard lstat(src, &st) == 0 else { return }
        guard !isSecret(rel), st.st_mode & S_IFMT == S_IFREG else { stamps[rel] = Stamp(st); return }
        if clonefile(src, dst, UInt32(CLONE_NOFOLLOW)) != 0 {
            // Not APFS, or another volume: make real copies of small files, within a budget.
            guard st.st_size <= 2_000_000, copied + Int(st.st_size) <= Self.maxCopyBudget,
                  copyfile(src, dst, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_STAT)) == 0 else { stamps[rel] = Stamp(st); return }
            copied += Int(st.st_size)
        }
    }

    private func removeCopy(_ rel: String) { stamps[rel] = nil; try? FileManager.default.removeItem(atPath: copyPath(rel)) }

    /// Cloning a whole folder is one call and over ten times faster than cloning its files.
    /// Folders holding anything that must not be copied are cloned piece by piece instead.
    private func keepCopies(_ scan: Scan) {
        var pending = [0]
        while let i = pending.popLast() {
            if isStopping { return }
            let f = scan.folders[i], dst = copyPath(f.rel)
            if !f.mixed, i != 0 {
                if clonefile(root + "/" + f.rel, dst, UInt32(CLONE_NOFOLLOW)) == 0 { continue }
                try? FileManager.default.removeItem(atPath: dst)
            }
            mkdir(dst, 0o700)
            for file in scan.files[f.files] { keepCopy(file) }
            pending += f.children
        }
    }

    // MARK: Scanning

    private struct Folder {
        let rel: String
        let parent: Int
        var files = 0..<0
        var children: [Int] = []
        /// Something below must not be copied, so this can't be cloned whole.
        var mixed = false
    }
    private struct Scan { var files: [String] = []; var folders: [Folder] = []; var truncated = false }

    /// Lists files level by level, so if the limit is reached the ones nearest the top are kept.
    private func scan(_ start: String) -> Scan {
        var s = Scan()
        s.folders.append(Folder(rel: start, parent: -1))
        var i = 0
        while i < s.folders.count, !isStopping {
            let dir = s.folders[i].rel, path = root + (dir.isEmpty ? "" : "/" + dir), first = s.files.count
            var st = stat()
            // A copy of a read-only folder could not be updated or deleted.
            if lstat(path, &st) != 0 || st.st_mode & 0o700 != 0o700 { s.folders[i].mixed = true }
            let entries = Self.list(path)
            if !dir.isEmpty, entries.contains(where: { $0.name == ".git" && !$0.isDirectory }), Git.isWorktree(path) {
                worktrees.insert(dir)
                s.folders[i].mixed = true
                i += 1
                continue
            }
            if entries.contains(where: { $0.name == ".gitignore" }) { ignoreRules[dir] = IgnoreRule.read(path + "/.gitignore") }
            for e in entries {
                let rel = dir.isEmpty ? e.name : dir + "/" + e.name
                if e.isDirectory {
                    if isIgnoredFolder(rel, name: e.name) { s.folders[i].mixed = true; continue }
                    s.folders[i].children.append(s.folders.count)
                    s.folders.append(Folder(rel: rel, parent: i))
                } else if e.name != ".DS_Store" {
                    if s.files.count >= Self.maxFiles { s.truncated = true; break }
                    if isSecret(rel) { s.folders[i].mixed = true }
                    s.files.append(rel)
                }
            }
            s.folders[i].files = first..<s.files.count
            if s.truncated {
                for k in i..<s.folders.count { s.folders[k].mixed = true }
                // Folders not visited yet hold unlisted files, so don't create or clone them.
                for k in s.folders.indices { s.folders[k].children.removeAll { $0 > i } }
                break
            }
            i += 1
        }
        for k in s.folders.indices.reversed() where s.folders[k].mixed && s.folders[k].parent >= 0 { s.folders[s.folders[k].parent].mixed = true }
        return s
    }

    private func isIgnoredFolder(_ rel: String, name: String) -> Bool {
        if Self.skippedDirectories.contains(name) || worktrees.contains(rel) { return true }
        if ignoreRules.isEmpty { return false }
        var base = rel
        while !base.isEmpty {
            base = (base as NSString).deletingLastPathComponent
            guard let rules = ignoreRules[base] else { continue }
            let inside = base.isEmpty ? rel : String(rel.dropFirst(base.count + 1))
            if rules.contains(where: { $0.matches(path: inside, name: name) }) { return true }
        }
        return false
    }

    /// Whether any folder above this path is ignored.
    private func isInsideIgnored(_ rel: String) -> Bool {
        var folder = (rel as NSString).deletingLastPathComponent
        while !folder.isEmpty {
            if isIgnoredFolder(folder, name: (folder as NSString).lastPathComponent) { return true }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return false
    }

    /// Folder entries. Symbolic links are not followed, so loops are impossible.
    public static func list(_ path: String) -> [(name: String, isDirectory: Bool)] {
        guard let dir = opendir(path) else { return [] }
        defer { closedir(dir) }
        var out: [(name: String, isDirectory: Bool)] = []
        while let entry = readdir(dir) {
            let type = entry.pointee.d_type
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name != ".", name != ".." { out.append((name, type == DT_DIR)) }
        }
        return out
    }

    // MARK: Watching

    private func startWatching() {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            let me = Unmanaged<Workspace>.fromOpaque(info!).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as! [String]
            me.handle(list, Array(UnsafeBufferPointer(start: flags, count: count)))
        }
        let folders = [root] + (gitFolder.map { $0.hasPrefix(root + "/") ? [] : [$0] } ?? [])
        stream = FSEventStreamCreate(nil, callback, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.15,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot))
        guard let stream else { return }
        // Events wait on this queue behind the first snapshot, so none are judged too early.
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    /// Watches one file directly: the one on screen. Folder events can arrive many seconds late when thousands
    /// of files change at once, as during an install.
    public func follow(_ rel: String?) {
        queue.async { [self] in
            guard rel != followedPath, !isStopping else { return }
            followedPath = rel
            watchFollowed(tries: 1)
        }
    }

    private func watchFollowed(tries: Int) {
        followed?.cancel()
        followed = nil
        guard let rel = followedPath, !isStopping else { return }
        // Opening a pipe would wait for its other end and stop everything here, so never wait.
        let fd = open(root + "/" + rel, O_EVTONLY | O_NONBLOCK)
        if fd < 0 {
            // Most tools replace a file instead of writing into it, so it can be missing for a moment.
            if tries < 5 { queue.asyncAfter(deadline: .now() + 0.05 * Double(tries)) { [weak self] in if let self, self.followedPath == rel, self.followed == nil { self.watchFollowed(tries: tries + 1) } } }
            return
        }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { close(fd); return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename], queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source, source === self.followed else { return }
            // What was watched is no longer the file at this path, so find the one that replaced it.
            if !source.data.isDisjoint(with: [.delete, .rename]) { self.watchFollowed(tries: 1) }
            self.checkFollowed()
        }
        followed = source
        source.resume()
        if tries > 1 { checkFollowed() }
    }

    /// Waits a moment, so a file written in pieces is looked at once.
    private func checkFollowed() {
        guard !isCheckPending else { return }
        isCheckPending = true
        queue.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self else { return }
            self.isCheckPending = false
            guard let rel = self.followedPath, !self.isStopping else { return }
            let before = self.changes[rel]
            self.evaluate(rel)
            if self.changes[rel] != before { self.publish([]) }
        }
    }

    private func handle(_ paths: [String], _ flags: [FSEventStreamEventFlags]) {
        let before = changes
        knownByLower = nil
        var gitChanged = false
        var folders: Set<String> = [], toRescan: Set<String> = []
        let moved = kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagMustScanSubDirs
        // Worktrees made or removed just now. Looked at first, since their files can come before the one that says what they are.
        for path in paths where path.hasSuffix("/.git") && path.hasPrefix(root + "/") {
            let folder = String(path.dropFirst(root.count + 1).dropLast(5))
            if folder.isEmpty { continue }
            if Git.isWorktree(root + "/" + folder) {
                if worktrees.insert(folder).inserted { changes = changes.filter { !$0.key.hasPrefix(folder + "/") } }
            } else if worktrees.remove(folder) != nil { toRescan.insert(folder) }
        }
        for (path, flag) in zip(paths, flags) {
            func has(_ f: Int) -> Bool { flag & FSEventStreamEventFlags(f) != 0 }
            // The opened folder itself was moved, deleted, or needs a full check.
            if path == root || has(kFSEventStreamEventFlagRootChanged) {
                if has(kFSEventStreamEventFlagRootChanged) || has(kFSEventStreamEventFlagMustScanSubDirs) { toRescan.insert("") }
                continue
            }
            if let gitFolder, path.hasPrefix(gitFolder), Self.isGitState(path.dropFirst(gitFolder.count)) { gitChanged = true }
            guard path.hasPrefix(root + "/") else { continue }
            let rel = String(path.dropFirst(root.count + 1)), name = (rel as NSString).lastPathComponent
            if rel.hasPrefix(".git/"), Self.isGitState(rel.dropFirst(4)) { gitChanged = true }
            if name == ".DS_Store" || isInsideIgnored(rel) { continue }
            let parent = (rel as NSString).deletingLastPathComponent
            // The tree doesn't need to know about a file that came and went, or not yet.
            defer { if truncated || known.contains(rel) || before[rel] != nil || changes[rel] == nil && has(kFSEventStreamEventFlagItemIsDir) || changes[rel] != nil && !isUnsettled(rel) { folders.insert(parent) } }
            if has(kFSEventStreamEventFlagItemIsDir) || has(kFSEventStreamEventFlagMustScanSubDirs) {
                // A moved folder is a single event that says nothing about the files inside.
                if has(moved), !isIgnoredFolder(rel, name: name) { toRescan.insert(rel); toRescan.insert(Self.spelling(rel, in: root)) }
            } else {
                if name == ".gitignore" { ignoreRules[parent] = IgnoreRule.read(path) }
                evaluate(rel)
                if has(kFSEventStreamEventFlagItemRenamed), known.contains(rel) { let now = Self.spelling(rel, in: root); if now != rel { evaluate(now) } }
                if rel == followedPath, followed == nil { watchFollowed(tries: 1) } // It came back.
            }
        }
        if gitChanged { DispatchQueue.main.async { [weak self] in self?.onGitChange?() } }
        rescan(toRescan)
        folders.formUnion(toRescan)
        if changes != before || !folders.isEmpty { publish(folders) }
    }

    /// Git's own files that say what is committed, staged and pushed.
    private static func isGitState(_ path: Substring) -> Bool {
        ["/index", "/HEAD", "/logs/HEAD", "/packed-refs", "/reftable/tables.list"].contains(path) || path.hasPrefix("/refs/")
    }

    /// Checks each folder once per batch, skipping any that sits inside another in the batch.
    private func rescan(_ folders: Set<String>) {
        func isCovered(_ rel: String, includingSelf: Bool) -> Bool {
            if includingSelf, folders.contains(rel) { return true }
            var p = rel
            while !p.isEmpty {
                p = (p as NSString).deletingLastPathComponent
                if folders.contains(p) { return true }
            }
            return false
        }
        if folders.isEmpty { return }
        for rel in folders where !isCovered(rel, includingSelf: false) {
            for f in scan(rel).files where !unchangedOnDisk(f) { evaluate(f) }
        }
        // Files that are gone don't show up in a scan.
        var st = stat()
        let roots = folders.map { $0.isEmpty ? "" : $0 + "/" }
        func vanished(_ f: String) -> Bool { roots.contains { $0.isEmpty || f.hasPrefix($0) } && lstat(root + "/" + f, &st) != 0 }
        let gone = known.filter(vanished) + changes.keys.filter { !known.contains($0) && vanished($0) }
        for f in gone { evaluate(f) }
    }

    /// Cheap check: a clone keeps the original's size and modification time.
    private func unchangedOnDisk(_ rel: String) -> Bool {
        guard changes[rel] == nil, known.contains(rel) else { return false }
        var a = stat(), b = stat()
        guard lstat(root + "/" + rel, &a) == 0, lstat(copyPath(rel), &b) == 0 else { return false }
        return Stamp(a) == Stamp(b)
    }

    /// How a path is written on disk, which may differ in capitals from how it was asked for.
    private static func spelling(_ rel: String, in folder: String) -> String {
        let fd = open(folder + "/" + rel, O_EVTONLY | O_NONBLOCK | O_SYMLINK)
        if fd < 0 { return rel }
        defer { close(fd) }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return rel }
        let found = String(String(cString: buffer).suffix(rel.count))
        return found.lowercased() == rel.lowercased() ? found : rel // A file with two names may answer with the other one.
    }

    /// A path not seen before may be one we know, with other capitals. Returns false if the path isn't written like this on disk.
    private func learnSpelling(_ rel: String) -> Bool {
        if Self.spelling(rel, in: root) != rel { return false }
        var st = stat()
        guard stamps[rel] != nil || lstat(copyPath(rel), &st) == 0 || isSecret(rel) else { return true } // Simply new.
        if knownByLower == nil { knownByLower = Dictionary(known.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a }) }
        if let old = knownByLower?[rel.lowercased()], known.contains(old), Self.spelling(old, in: root) != old {
            known.remove(old)
            known.insert(rel)
            knownByLower?[rel.lowercased()] = rel
            stamps[rel] = stamps.removeValue(forKey: old)
            changes[old] = nil
        }
        return true
    }

    private func evaluate(_ rel: String) {
        let path = root + "/" + rel
        var st = stat()
        var kind: Change.Kind?
        if lstat(path, &st) == 0 {
            if st.st_mode & S_IFMT == S_IFDIR { return }
            if !known.contains(rel) {
                if !learnSpelling(rel) { changes[rel] = nil; return }
                // Made while its folder was being copied, so it is in the copy but nobody has read it.
                if !known.contains(rel) { removeCopy(rel) }
            }
            var copy = stat()
            if lstat(copyPath(rel), &copy) == 0, copy.st_mode & S_IFMT == S_IFREG {
                let same = copy.st_size == st.st_size && (Stamp(st) == Stamp(copy)
                    || (st.st_size <= Self.maxCompareSize && st.st_mode & S_IFMT == S_IFREG && FileManager.default.contentsEqual(atPath: path, andPath: copyPath(rel))))
                if !same { kind = .modified }
            } else if let stamp = stamps[rel] {
                if stamp != Stamp(st) { kind = .modified }
            } else if known.contains(rel) || truncated {
                if Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1e9 > openedAt { kind = .modified }
            } else { kind = .added }
        } else if known.contains(rel) { kind = .deleted }
        if let kind {
            let modified = Date(timeIntervalSince1970: Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1e9)
            let date = kind == .deleted ? (changes[rel]?.kind == .deleted ? changes[rel]!.date : Date()) : modified
            if kind != .added { fresh[rel] = nil } else if changes[rel]?.kind != .added { fresh[rel] = Date(); checkFresh() }
            changes[rel] = Change(kind: kind, date: date)
        } else { changes[rel] = nil; fresh[rel] = nil }
    }

    /// Whether a file is too new to be listed. One that was moved here isn't.
    private func isUnsettled(_ rel: String) -> Bool { fresh[rel] != nil && moves[rel] == nil }

    private func checkFresh() {
        if isFreshCheckPending { return }
        isFreshCheckPending = true
        queue.asyncAfter(deadline: .now() + Self.settling) { [weak self] in
            guard let self, !self.isStopping else { return }
            self.isFreshCheckPending = false
            let limit = Date().addingTimeInterval(0.02 - Self.settling)
            var folders: Set<String> = [], st = stat()
            for rel in self.fresh.filter({ $0.value <= limit }).keys {
                self.fresh[rel] = nil
                if lstat(self.root + "/" + rel, &st) != 0 { self.evaluate(rel) } else { folders.insert((rel as NSString).deletingLastPathComponent) }
            }
            if !folders.isEmpty { self.publish(folders) }
            if !self.fresh.isEmpty { self.checkFresh() }
        }
    }

    /// Finds deleted files that came back under another name. Each pair stays until one of the two changes sides.
    private func findMoves() {
        moves = moves.filter { changes[$0.key]?.kind == .added && changes[$0.value]?.kind == .deleted }
        let paired = Set(moves.values)
        let gone = changes.filter { $0.value.kind == .deleted && !paired.contains($0.key) && !isSecret($0.key) }
        let new = gone.isEmpty ? [:] : changes.filter { $0.value.kind == .added && moves[$0.key] == nil && !isSecret($0.key) }
        let unpaired = new.isEmpty ? [:] : gone.merging(new) { a, _ in a }.mapValues(\.date)
        if unpaired == compared { return }
        let began = Date()
        if began < compareAgain {
            if !isCompareDue {
                isCompareDue = true
                queue.asyncAfter(deadline: .now() + compareAgain.timeIntervalSince(began)) { [weak self] in
                    self?.isCompareDue = false
                    if self?.isStopping == false { self?.publish([]) }
                }
            }
            return
        }
        defer { compareAgain = Date().addingTimeInterval(10 * Date().timeIntervalSince(began)) }
        compared = unpaired
        // Moving a file keeps its size and date, so most are found without reading them. Files from an archive share dates
        // in whole seconds, which prove nothing.
        func stamp(_ path: String) -> Stamp? { var st = stat(); return lstat(path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG && st.st_mtimespec.tv_nsec != 0 ? Stamp(st) : nil }
        let same = MovedFiles.match(gone: gone.keys.reduce(into: [:]) { $0[$1] = stamp(copyPath($1)) }, new: new.keys.reduce(into: [:]) { $0[$1] = stamp(root + "/" + $1) })
        moves.merge(same) { a, _ in a }
        let found = Set(same.values)
        moves.merge(MovedFiles.find(gone: gone.keys.filter { !found.contains($0) }, new: new.keys.filter { same[$0] == nil }, old: { MovedFiles.read(copyPath($0)) }, now: { MovedFiles.read(root + "/" + $0) })) { a, _ in a }
    }

    private func publish(_ folders: Set<String>) {
        findMoves()
        var list = fresh.isEmpty ? changes : changes.filter { !isUnsettled($0.key) }
        for (path, old) in moves {
            list[path] = Change(kind: .modified, date: changes[path]!.date, movedFrom: old)
            list[old] = nil
        }
        DispatchQueue.main.async { [weak self] in self?.onChange?(list, folders) }
    }
}
