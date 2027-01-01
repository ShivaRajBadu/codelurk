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
/// and work without git. `FolderMemory` says what stays of them when the app closes.
/// All mutable state is confined to `queue`.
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
    let queue = DispatchQueue(label: "codelurk.workspace", qos: .userInitiated)
    /// Where the copies are: in the folder's memory, or for this session only.
    private var store: String
    private let remembers: Bool
    private var memory: FolderMemory?
    /// Whether every file has its copy. Until then they say nothing about what was read.
    private var isComplete = false
    /// Copies that are too much to keep when the app closes. Nil until that is known.
    private var heavy: Set<String>?
    /// Copies that were made or removed since then.
    private var touched: Set<String> = []
    /// Called once on the main queue if the folder was open before, with the number of changes since it was last read.
    public var onReturn: ((Int) -> Void)?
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
    private var watcher: FolderWatcher?
    private let watchesFolder: Bool
    private var followed: FileWatcher?
    private var followedPath: String?
    private var isCheckPending = false
    private let stopLock = NSLock()
    private var stopRequested = false
    private var isStopped = false
    /// The file list during the first copy, and anyone waiting for it. Guarded by `stopLock`.
    private var firstList: (files: [String], partial: Bool)?
    private var listWaiters: [([String], Bool) -> Void] = []
    private var isListing = true
    private var isStopping: Bool { stopLock.lock(); defer { stopLock.unlock() }; return stopRequested }

    private static let sessions = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("CodeLurk/sessions").path

    /// - Parameters:
    ///   - remembers: Whether to know next time what was read this time.
    ///   - watchesFolder: False only in tests, to see what works without folder events.
    public init(root path: String, remembers: Bool = false, watchesFolder: Bool = true) {
        self.watchesFolder = watchesFolder
        self.remembers = remembers
        // FSEvents reports real paths, so /tmp must become /private/tmp.
        if let real = realpath(path, nil) { root = String(cString: real); free(real) } else { root = path }
        store = Self.sessions + "/\(getpid())-\(UUID().uuidString)"
    }

    /// A folder for something else that is only needed while the app runs. It goes with the copies.
    public static func ownFolder(_ name: String) -> String { sessions + "/\(getpid())-" + name }

    /// From now on, folders that are opened with `remembers` are still known at the next launch.
    public static func keepMemory() { FolderMemory.place = FolderMemory.usualPlace }
    /// Forgets what was read, except in folders that are open.
    public static func forgetFolders() { FolderMemory.clean(all: true) }

    /// Removes copies left behind by a session that crashed, and what nobody needs any more.
    public static func removeStaleSessions() {
        FolderMemory.clean()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: sessions)) ?? [] {
            guard let pid = pid_t(name.prefix { $0 != "-" }), pid != getpid() else { continue }
            if kill(pid, 0) != 0, errno == ESRCH { discard(sessions + "/" + name) }
        }
    }

    /// Deletes in a separate process, so quitting is instant however many files there are.
    public static func discard(_ path: String) {
        let rm = Process()
        rm.executableURL = URL(fileURLWithPath: "/bin/rm")
        rm.arguments = ["-rf", path]
        rm.standardError = FileHandle.nullDevice
        if (try? rm.run()) == nil { try? FileManager.default.removeItem(atPath: path) }
    }

    public func start(ready: (() -> Void)? = nil) {
        if watchesFolder { startWatching() }
        queue.async { [self] in
            if remembers { memory = FolderMemory(root) }
            if let memory { store = memory.path }
            let before = memory?.load()
            isReturn = before != nil
            if !isReturn { memory?.clear() }
            try? FileManager.default.createDirectory(atPath: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if canLook() { look(before) } else {
                publishFirstList(Scan())
                if let before { recall(before, Scan()) }
                stopLock.lock(); firstList = nil; stopLock.unlock()
                isComplete = isReturn
            }
            if isStopping, !isReturn { return }
            if let ready { DispatchQueue.main.async(execute: ready) }
        }
    }
    /// The first look at the folder. If it wasn't open before, everything in it counts as read from now on.
    private func look(_ before: FolderMemory.State?) {
        let scan = scan("")
        truncated = scan.truncated
        publishFirstList(scan)
        if let before { recall(before, scan) } else {
            known = Set(scan.files)
            keepCopies(scan)
        }
        stopLock.lock(); firstList = nil; stopLock.unlock()
        if isStopping, before == nil { return }
        isComplete = true
        guard let memory else { return }
        if before == nil { memory.save(isPartial: truncated, stamps: stamps) } // From here on, even a crash loses nothing.
        // Nobody waits for this.
        let all = known, folder = copyPath("") + "/"
        DispatchQueue.global(qos: .utility).async { [weak self] in let h = Self.tooMuch(all, in: folder); self?.queue.async { [weak self] in self?.heavy = h } }
    }
    /// The folder was open before, and this knows what was read then. Good to read once `start` has called back.
    public private(set) var isReturn = false

    /// Why the opened folder can't be looked at. Until that is over, everything stays as it was last known.
    public enum Trouble {
        /// It was moved or deleted, or its disk isn't connected.
        case gone
        /// The system asked the person, who said no.
        case notAllowed
        /// The folder's own rights don't let this person in, or the disk has a problem.
        case locked
    }
    /// Called on the main queue when that begins, and with nil when it is over.
    public var onTrouble: ((Trouble?) -> Void)?
    private var trouble: Trouble?, isLookingAgain = false
    private func canLook() -> Bool {
        var now: Trouble?
        if let d = opendir(root) { closedir(d) } else { now = Self.isGone(errno) ? .gone : errno == EPERM ? .notAllowed : .locked }
        if now != trouble {
            trouble = now
            DispatchQueue.main.async { [weak self] in self?.onTrouble?(now) }
            if now != nil, !isLookingAgain, watchesFolder { lookAgain() }
        }
        return now == nil
    }
    /// Not every system says when a folder is back.
    private func lookAgain() {
        isLookingAgain = true
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, !self.isStopping else { return }
            self.isLookingAgain = false
            if self.trouble == nil { return }
            guard self.canLook() else { if !self.isLookingAgain { self.lookAgain() }; return }
            self.handle([(self.root, .rootChanged)])
        }
    }

    /// Folders inside that this person may not look into. What happened there is found out once they open.
    private var closed: Set<String> = []
    private func hasOpened(_ rel: String) -> Bool {
        if access(root + "/" + rel, R_OK | X_OK) == 0 { return closed.remove(rel) != nil }
        if errno == EACCES { closed.insert(rel) }
        return false
    }

    // MARK: Memory

    /// Finds out what happened while the app was closed.
    private func recall(_ before: FolderMemory.State, _ scan: Scan) {
        truncated = truncated || before.isPartial
        stamps = before.stamps
        known = Set(stamps.keys)
        var folders = [""]
        while let f = folders.popLast() {
            for e in Self.list(copyPath(f)) where e.name != ".DS_Store" {
                let rel = f.isEmpty ? e.name : f + "/" + e.name
                if e.isDirectory { folders.append(rel) } else { known.insert(rel) }
            }
        }
        compare(scan, in: [""])
        // What wasn't worth keeping is, for as long as the app is open.
        for (rel, stamp) in before.stamps where changes[rel] == nil && !isSecret(rel) { copyAgain(rel, stamp) }
        fresh = [:] // Whatever is new has been there for a while.
        let all = changes.count
        if all > 0 { publish([]) }
        DispatchQueue.main.async { [weak self] in self?.onReturn?(all) }
    }

    /// Copies a file of which only the size and date was kept, if it still has those.
    private func copyAgain(_ rel: String, _ stamp: Stamp) {
        var st = stat()
        guard lstat(root + "/" + rel, &st) == 0, st.st_mode & S_IFMT == S_IFREG, Stamp(st) == stamp else { return }
        makeParent(rel)
        stamps[rel] = nil
        keepCopy(rel)
        if stamps[rel] == nil, lstat(copyPath(rel), &st) == 0, Stamp(st) == stamp { return }
        // Too large, or changed in this very moment.
        try? FileManager.default.removeItem(atPath: copyPath(rel))
        stamps[rel] = stamp
        evaluate(rel)
    }

    /// The copies that must not stay when the app closes.
    private static func tooMuch(_ all: Set<String>, in folder: String) -> Set<String> {
        var st = stat(), heavy: Set<String> = [], total: off_t = 0
        // Those near the top come first, as everywhere.
        for rel in all.sorted(by: { ($0.utf8.count, $0) < ($1.utf8.count, $1) }) where lstat(folder + rel, &st) == 0 {
            if st.st_size > FolderMemory.maxFile || total + st.st_size > FolderMemory.maxFolder { heavy.insert(rel) } else { total += st.st_size }
        }
        return heavy
    }

    /// Keeps what is worth it. The rest goes in a process of its own, so nobody waits when they quit.
    private func remember(_ memory: FolderMemory) -> Bool {
        var st = stat()
        let gone = (heavy ?? Self.tooMuch(known, in: copyPath("") + "/")).subtracting(touched).union(touched.filter { lstat(copyPath($0), &st) == 0 && st.st_size > FolderMemory.maxFile })
        for rel in gone where lstat(copyPath(rel), &st) == 0 { stamps[rel] = Stamp(st) }
        guard memory.save(isPartial: truncated, stamps: stamps) else { return false }
        let list = store + "/heavy"
        if gone.isEmpty { return true }
        guard FileManager.default.createFile(atPath: list, contents: Data(gone.map { copyPath($0) + "\0" }.joined().utf8)) else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", #"xargs -0 rm -f -- < "$1"; rm -f -- "$1""#, "sh", list]
        p.standardError = FileHandle.nullDevice
        return (try? p.run()) != nil
    }

    /// Runs on `queue` so it can never race an event callback. Pass wait when quitting.
    public func stop(wait: Bool = false) {
        stopLock.lock(); stopRequested = true; stopLock.unlock()
        let work = { [self] in
            // A window that closes stops it, and so does the app when it quits.
            if isStopped { return }
            isStopped = true
            watcher?.stop()
            watcher = nil
            followed?.stop()
            followed = nil
            followedPath = nil
            if let memory { if !isComplete || !remember(memory) { memory.clear() } } else { Self.discard(store) }
            memory = nil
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
            if canLook() { for rel in Array(changes.keys) where !isUnsettled(rel) { acceptDisk(rel) } } // Only what could be seen.
            publish([])
        }
    }

    private func acceptDisk(_ rel: String) {
        var st = stat()
        let isThere = lstat(root + "/" + rel, &st) == 0
        if !isThere, !Self.isGone(errno) { return }
        removeCopy(rel)
        if isThere { known.insert(rel); makeParent(rel); keepCopy(rel) } else { known.remove(rel) }
        changes[rel] = nil
    }
    /// Other errors mean that nobody knows, for example because the folder is closed to the app for now.
    private static func isGone(_ error: Int32) -> Bool { error == ENOENT || error == ENOTDIR }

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
        if !System.clone(src, dst) {
            // Another disk, or one that can’t do that: make real copies of small files, within a budget.
            guard st.st_size <= 2_000_000, copied + Int(st.st_size) <= Self.maxCopyBudget,
                  System.copy(src, dst) else { stamps[rel] = Stamp(st); return }
            copied += Int(st.st_size)
        }
    }

    private func removeCopy(_ rel: String) {
        stamps[rel] = nil
        if memory != nil { touched.insert(rel) }
        try? FileManager.default.removeItem(atPath: copyPath(rel))
    }

    /// Cloning a whole folder is one call and over ten times faster than cloning its files.
    /// Folders holding anything that must not be copied are cloned piece by piece instead.
    private func keepCopies(_ scan: Scan) {
        var pending = [0]
        while let i = pending.popLast() {
            if isStopping { return }
            let f = scan.folders[i], dst = copyPath(f.rel)
            if !f.mixed, i != 0 {
                if System.clone(root + "/" + f.rel, dst) { continue }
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
            if lstat(path, &st) != 0 || st.st_mode & 0o700 != 0o700 {
                s.folders[i].mixed = true
                if !dir.isEmpty { _ = hasOpened(dir) }
            }
            watcher?.add(path) // Before it is listed, so nothing falls between the two.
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
            base = base.parentFolder
            guard let rules = ignoreRules[base] else { continue }
            let inside = base.isEmpty ? rel : String(rel.dropFirst(base.count + 1))
            if rules.contains(where: { $0.matches(path: inside, name: name) }) { return true }
        }
        return false
    }

    /// Whether any folder above this path is ignored.
    private func isInsideIgnored(_ rel: String) -> Bool {
        var folder = rel.parentFolder
        while !folder.isEmpty {
            if isIgnoredFolder(folder, name: (folder as NSString).lastPathComponent) { return true }
            folder = folder.parentFolder
        }
        return false
    }

    /// Folder entries. Symbolic links are not followed, so loops are impossible.
    public static func list(_ path: String) -> [(name: String, isDirectory: Bool)] {
        guard let dir = opendir(path) else { return [] }
        defer { closedir(dir) }
        var out: [(name: String, isDirectory: Bool)] = []
        while let entry = readdir(dir) {
            let type = Int32(entry.pointee.d_type)
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: $0.pointee)) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            var isFolder = type == Int32(DT_DIR)
            // Some disks don't say.
            if type == Int32(DT_UNKNOWN) { var st = stat(); isFolder = lstat(path + "/" + name, &st) == 0 && st.st_mode & S_IFMT == S_IFDIR }
            out.append((name, isFolder))
        }
        return out
    }

    // MARK: Watching

    private func startWatching() {
        let folders = [root] + (gitFolder.map { $0.hasPrefix(root + "/") ? [] : [$0] } ?? [])
        // Events wait on this queue behind the first snapshot, so none are judged too early.
        watcher = FolderWatcher(folders, on: queue) { [weak self] in self?.handle($0) }
        watchGit()
    }

    /// Where folders are watched one by one, git's own aren't among those that are scanned.
    private func watchGit() {
        #if !os(macOS)
        guard let gitFolder else { return }
        var folders = [gitFolder, gitFolder + "/logs", gitFolder + "/reftable", gitFolder + "/refs"], i = 3
        while i < folders.count {
            folders += Self.list(folders[i]).filter(\.isDirectory).map { folders[i] + "/" + $0.name }
            i += 1
        }
        for f in folders { watcher?.add(f) }
        #endif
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
        followed?.stop()
        followed = nil
        guard let rel = followedPath, !isStopping else { return }
        followed = FileWatcher(root + "/" + rel, on: queue) { [weak self] me, isGone in
            guard let self, me === self.followed else { return }
            // What was watched is no longer the file at this path, so find the one that replaced it.
            if isGone { self.watchFollowed(tries: 1) }
            self.checkFollowed()
        }
        if followed == nil {
            // Most tools replace a file instead of writing into it, so it can be missing for a moment.
            if tries < 5 { queue.asyncAfter(deadline: .now() + 0.05 * Double(tries)) { [weak self] in if let self, self.followedPath == rel, self.followed == nil { self.watchFollowed(tries: tries + 1) } } }
            return
        }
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

    /// Checks make up events here that the system only sends when it is very busy.
    func handle(_ events: [(path: String, what: FileEvent)]) {
        let before = changes
        knownByLower = nil
        var gitChanged = false
        var folders: Set<String> = [], toRescan: Set<String> = []
        let moved: FileEvent = [.created, .renamed, .removed, .lookInside]
        // Worktrees made or removed just now. Looked at first, since their files can come before the one that says what they are.
        for (path, _) in events where path.hasSuffix("/.git") && path.hasPrefix(root + "/") {
            let folder = String(path.dropFirst(root.count + 1).dropLast(5))
            if folder.isEmpty { continue }
            if Git.isWorktree(root + "/" + folder) {
                if worktrees.insert(folder).inserted { changes = changes.filter { !$0.key.hasPrefix(folder + "/") } }
            } else if worktrees.remove(folder) != nil { toRescan.insert(folder) }
        }
        for (path, what) in events {
            // When too much happens at once, the system only names a folder that has all of it inside. It can be above this one.
            func mayBeIn(_ place: String) -> Bool { what.contains(.lookInside) && (place + "/").hasPrefix(path == "/" ? path : path + "/") }
            // The opened folder itself was moved, deleted, or needs a full check.
            if path == root || what.contains(.rootChanged) || mayBeIn(root) {
                let couldNotLook = trouble != nil
                if canLook(), couldNotLook || !what.isDisjoint(with: [.rootChanged, .lookInside]) { toRescan.insert(""); gitChanged = true }
                continue
            }
            if let gitFolder, path.hasPrefix(gitFolder) ? what.contains(.lookInside) || Self.isGitState(path.dropFirst(gitFolder.count)) : mayBeIn(gitFolder) { gitChanged = true }
            guard path.hasPrefix(root + "/") else { continue }
            let rel = String(path.dropFirst(root.count + 1)), name = (rel as NSString).lastPathComponent
            if rel.hasPrefix(".git/"), Self.isGitState(rel.dropFirst(4)) { gitChanged = true }
            if name == ".DS_Store" || isInsideIgnored(rel) { continue }
            let parent = rel.parentFolder
            // The tree doesn't need to know about a file that came and went, or not yet.
            defer { if truncated || known.contains(rel) || before[rel] != nil || changes[rel] == nil && what.contains(.isFolder) || changes[rel] != nil && !isUnsettled(rel) { folders.insert(parent) } }
            if !what.isDisjoint(with: [.isFolder, .lookInside]) {
                // A moved folder is a single event that says nothing about the files inside.
                if hasOpened(rel) || !what.isDisjoint(with: moved), !isIgnoredFolder(rel, name: name) { toRescan.insert(rel); toRescan.insert(Self.spelling(rel, in: root)) }
            } else {
                if name == ".gitignore" { ignoreRules[parent] = IgnoreRule.read(path) }
                evaluate(rel)
                if what.contains(.renamed), known.contains(rel) { let now = Self.spelling(rel, in: root); if now != rel { evaluate(now) } }
                if rel == followedPath, followed == nil { watchFollowed(tries: 1) } // It came back.
            }
        }
        if gitChanged { watchGit(); DispatchQueue.main.async { [weak self] in self?.onGitChange?() } }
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
                p = p.parentFolder
                if folders.contains(p) { return true }
            }
            return false
        }
        if folders.isEmpty || !canLook() { return }
        if !isComplete { // It couldn't be looked at when it was opened.
            look(nil)
            return publish([""])
        }
        for rel in folders where !isCovered(rel, includingSelf: false) { compare(scan(rel), in: []) }
        compare(Scan(), in: folders)
    }

    /// Looks for changes in what a scan found, and for files in these folders that are gone, since those don't show up in a scan.
    private func compare(_ scan: Scan, in folders: Set<String>) {
        for f in scan.files where !unchangedOnDisk(f) { evaluate(f) }
        if folders.isEmpty { return }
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
        guard let found = System.spelling(folder + "/" + rel, last: rel.count) else { return rel }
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
            let hasCopy = lstat(copyPath(rel), &copy) == 0
            if hasCopy, copy.st_mode & S_IFMT == S_IFREG {
                let same = copy.st_size == st.st_size && (Stamp(st) == Stamp(copy)
                    || (st.st_size <= Self.maxCompareSize && st.st_mode & S_IFMT == S_IFREG && FileManager.default.contentsEqual(atPath: path, andPath: copyPath(rel))))
                if !same { kind = .modified }
            } else if let stamp = stamps[rel] ?? (hasCopy ? Stamp(copy) : nil) { // A link, for example.
                if stamp != Stamp(st) { kind = .modified }
            } else if known.contains(rel) || truncated {
                if Double(st.modified.tv_sec) + Double(st.modified.tv_nsec) / 1e9 > openedAt { kind = .modified }
            } else { kind = .added }
        } else {
            // Its folder may be closed to the app for a while, or on a disk that was unplugged. Only what is surely gone was deleted.
            guard Self.isGone(errno), lstat(root, &st) == 0 else { return }
            if known.contains(rel) { kind = .deleted }
        }
        if let kind {
            let modified = Date(timeIntervalSince1970: Double(st.modified.tv_sec) + Double(st.modified.tv_nsec) / 1e9)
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
                if lstat(self.root + "/" + rel, &st) != 0 { self.evaluate(rel) } else { folders.insert(rel.parentFolder) }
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
        func stamp(_ path: String) -> Stamp? { var st = stat(); return lstat(path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG && st.modified.tv_nsec != 0 ? Stamp(st) : nil }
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

extension String {
    /// For paths inside the opened folder: "src/app" for "src/app/main.ts", and nothing for "main.ts".
    /// What Foundation has for this ends the program on Linux when a name has only one letter.
    var parentFolder: String { utf8.lastIndex(of: UInt8(ascii: "/")).map { String(self[..<$0]) } ?? "" }
}
