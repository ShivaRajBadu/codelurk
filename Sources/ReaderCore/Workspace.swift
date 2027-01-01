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
    /// Checks set it lower.
    public internal(set) static var maxFiles = 100_000
    /// Above this size, compare size and date instead of reading both versions.
    static let maxCompareSize: off_t = 20_000_000
    static let maxCopyBudget = 200_000_000

    public let root: String
    /// Called on the main queue with all unread changes and the folders whose listing may have changed.
    public var onChange: (([String: Change], Set<String>) -> Void)?

    /// Called on the main queue after a commit, checkout, staging or push in the opened folder's repository.
    public var onGitChange: (() -> Void)?
    /// What is on screen was edited in another place, because a link leads there. So it isn't a change here.
    public var onEditElsewhere: (() -> Void)?

    /// Not a background priority: edits must show up promptly while an agent keeps the machine busy.
    let queue = DispatchQueue(label: "codelurk.workspace", qos: .userInitiated)
    /// Where the copies are: in the folder's memory, or for this session only.
    private var store: String
    private var copies: Copies
    private let remembers: Bool
    private var memory: FolderMemory?
    /// Whether every file has its copy. Until then they say nothing about what was read.
    private var isComplete = false
    /// Whether everything was compared with what was read. Until then, what was known about dates stays as it was.
    private var isCompared = false
    /// What the copies take, and those that are too much to keep when the app closes. Nil until that is known.
    private var count: Copies.Count?
    /// Copies that were made or removed since then.
    private var touched: Set<String> = []
    /// Called once on the main queue if the folder was open before, with the number of changes since it was last read.
    public var onReturn: ((Int) -> Void)?
    private var known: Set<String> = []
    /// `known` by lower case names, and the lower case names in `stamps`. Made when needed, and only good for one batch of events.
    private var knownByLower: [String: String]?, stampedByLower: Set<String>?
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
    /// Files that aren't known one by one, because there are too many, have changed if their date is later than this.
    private var since = Date().timeIntervalSince1970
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
        copies = Copies(store + "/files")
    }

    /// A folder for something else that is only needed while the app runs. It goes with the copies.
    public static func ownFolder(_ name: String) -> String { sessions + "/\(getpid())-" + name }
    /// Removes those of them whose names start like this.
    public static func discardOwnFolders(_ start: String) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: sessions)) ?? [] where name.hasPrefix("\(getpid())-" + start) { discard(sessions + "/" + name) }
    }

    /// From now on, folders that are opened with `remembers` are still known at the next launch.
    public static func keepMemory() { FolderMemory.place = FolderMemory.usualPlace }
    /// Forgets what was read, except in folders that are open.
    public static func forgetFolders() { FolderMemory.clean(all: true) }
    /// Whether there are any to forget.
    public static func remembersFolders(except open: [String]) -> Bool {
        let all = FolderMemory.place.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0) } ?? []
        return !Set(all).subtracting(open.map(FolderMemory.name)).isEmpty
    }

    /// Removes copies left behind by a session that crashed, and what nobody needs any more.
    public static func removeStaleSessions() {
        FolderMemory.clean()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: sessions)) ?? [] {
            guard let pid = pid_t(name.prefix { $0 != "-" }), pid != getpid() else { continue }
            if kill(pid, 0) != 0, errno == ESRCH { discard(sessions + "/" + name) }
        }
    }

    /// Out of the way at once. The files go in a process of their own.
    public static func putAway(_ path: String) {
        let old = ownFolder("old-" + UUID().uuidString)
        try? FileManager.default.createDirectory(atPath: sessions, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if rename(path, old) == 0 { discard(old) } else if errno != ENOENT { try? FileManager.default.removeItem(atPath: path) }
    }
    /// Deletes in a separate process, so quitting is instant however many files there are. Files that are locked have locked
    /// copies. Links go without being followed.
    public static func discard(_ path: String) {
        let rm = Process()
        rm.executableURL = URL(fileURLWithPath: "/bin/sh")
        rm.arguments = ["-c", #"rm -rf -- "$1" || { find "$1" ! -type l -exec chflags nouchg,nouappnd {} +; rm -rf -- "$1"; }"#, "sh", path]
        rm.standardError = FileHandle.nullDevice
        if (try? rm.run()) == nil { try? FileManager.default.removeItem(atPath: path) }
    }

    public func start(ready: (() -> Void)? = nil) {
        if watchesFolder { startWatching() }
        queue.async { [self] in
            // What is there comes first, since finding out what was read can take a moment.
            let found = canLook() ? scan("") : nil
            publishFirstList(found ?? Scan())
            if remembers { memory = FolderMemory(root); isInUse = memory == nil && FolderMemory.isInUse(root) }
            if let memory { store = memory.path; copies = Copies(store + "/files") }
            copies.onLink = { [weak self] rel, link in if let self, self.known.contains(rel) { self.stamps[rel] = Stamp(link) } }
            let before = memory?.load()
            isReturn = before != nil
            isNew = memory != nil && !isReturn
            if !isReturn { memory?.clear() }
            try? FileManager.default.createDirectory(atPath: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if let found { look(found, before) } else {
                if let before { recall(before, Scan()) }
                isComplete = isReturn
            }
            stopLock.lock(); firstList = nil; stopLock.unlock()
            if isStopping, !isReturn { return }
            if let ready { DispatchQueue.main.async(execute: ready) }
        }
    }
    /// The first look at the folder. If it wasn't open before, everything in it counts as read from now on.
    private func look(_ scan: Scan, _ before: FolderMemory.State?) {
        truncated = scan.truncated
        if let before { recall(before, scan) } else {
            known = Set(scan.files)
            keepCopies(scan)
            if isStopping { return }
            isCompared = true
            memory?.save(isPartial: truncated, since: since, stamps: stamps) // From here on, even a crash loses nothing.
            countCopies()
        }
        isComplete = true
    }
    /// Nobody waits for this, not even when they quit.
    private func countCopies() {
        guard memory != nil else { return }
        touched = []
        let all = known, place = copies.place
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let c = Copies.count(all, in: place, maxFile: FolderMemory.maxFile, maxAll: FolderMemory.maxFolder)
            self?.queue.async { [weak self] in self?.count = c }
        }
    }
    /// Another copy of the app has this folder open, and that one knows what was read. Good to read once `start` has called back.
    public private(set) var isInUse = false
    /// The folder was open before, and this knows what was read then. Good to read once `start` has called back.
    public private(set) var isReturn = false
    /// Nothing is known from before, but from now on it is. Good to read once `start` has called back.
    public private(set) var isNew = false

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
        memory?.renew()
        (truncated, since, stamps) = (truncated || before.isPartial, before.since, before.stamps)
        known = Set(stamps.keys)
        var folders = [""]
        while let f = folders.popLast() {
            for e in Self.list(copies.path(f)) where e.name != ".DS_Store" {
                let rel = f.isEmpty ? e.name : f + "/" + e.name
                if e.isDirectory { folders.append(rel) } else { known.insert(rel) }
            }
        }
        compare(scan, in: [""])
        if truncated, !scan.truncated, trouble == nil, !isStopping {
            // There were more files than can be known, and now there aren't. Those with an older date count as read.
            var st = stat()
            for f in scan.files where !known.contains(f) && changes[f] == nil && lstat(root + "/" + f, &st) == 0 { known.insert(f); stamps[f] = Stamp(st) }
            truncated = false
        }
        isCompared = trouble == nil && !isStopping
        fresh = [:] // Whatever is new has been there for a while.
        if !changes.isEmpty { publish([]) }
        let all = changes.count - moves.count
        DispatchQueue.main.async { [weak self] in self?.onReturn?(all) }
        // What wasn't worth keeping is, for as long as the app is open.
        copyAgain(stamps.filter { !isSecret($0.key) && changes[$0.key] == nil }.map(\.key)[...])
    }

    /// Copies files of which only the size and date was kept. Bit by bit, so that edits show up meanwhile.
    private func copyAgain(_ rest: ArraySlice<String>) {
        if isStopping { return }
        let before = changes
        for rel in rest.prefix(500) { copyAgain(rel) }
        if changes != before { publish([]) }
        if rest.count > 500 { queue.async { [weak self] in self?.copyAgain(rest.dropFirst(500)) } } else { countCopies() }
    }
    private func copyAgain(_ rel: String) {
        // Only what still is as it was read.
        guard let stamp = stamps[rel], changes[rel] == nil, case .file(let st) = find(rel), st.isFile, Stamp(st) == stamp, copies.look(rel) == nil else { return }
        stamps[rel] = nil
        keepCopy(rel)
        if let copy = copies.look(rel), Stamp(copy) == stamp { return }
        // Too large, or changed in this very moment.
        copies.remove(rel)
        stamps[rel] = stamp
        evaluate(rel)
    }

    /// The copies that must not stay when the app closes.
    private func tooMuch() -> Set<String> {
        if let count {
            // Counting them all takes a while. It is only needed if what came since then doesn't fit any more.
            let sizes = touched.compactMap { copies.look($0)?.st_size }
            if sizes.allSatisfy({ $0 <= FolderMemory.maxFile }), count.total + sizes.reduce(0, +) <= FolderMemory.maxFolder { return count.heavy.subtracting(touched) }
        }
        return Copies.count(known, in: copies.place, maxFile: FolderMemory.maxFile, maxAll: FolderMemory.maxFolder).heavy
    }

    /// Keeps what is worth it. The rest goes in a process of its own, so nobody waits when they quit. If this can't be written down,
    /// what was written down before is still as good as after a crash.
    private func remember(_ memory: FolderMemory) {
        let gone = tooMuch().filter { rel in copies.look(rel).map { stamps[rel] = Stamp($0) } != nil }
        // Files that aren't known one by one, and that nobody has read since they changed.
        for (rel, c) in changes where c.kind == .modified && !known.contains(rel) { stamps[rel] = .unknown }
        if memory.save(isPartial: truncated, since: isCompared ? Date().timeIntervalSince1970 : since, stamps: stamps), !gone.isEmpty { memory.remove(gone.map(copies.path)) }
    }

    /// Runs on `queue` so it can never race an event callback. Pass wait when quitting.
    public func stop(wait: Bool = false) {
        stopLock.lock(); let isFirst = !stopRequested; stopRequested = true; stopLock.unlock()
        if isFirst { FolderMemory.isClosing(root, true) }
        let work = { [self] in
            // A window that closes stops it, and so does the app when it quits.
            if isStopped { return }
            isStopped = true
            watcher?.stop()
            watcher = nil
            followed?.stop()
            followed = nil
            followedPath = nil
            if let memory { if isComplete { remember(memory) } else { memory.clear() } } else { Self.discard(store) }
            copies.close()
            memory = nil
            FolderMemory.isClosing(root, false)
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
            let old = moves[rel] ?? rel
            // Too large to compare, so don't fill the memory with it.
            if let d = copies.read(old, upTo: Self.maxCompareSize) { completion(.content(d)) }
            else { completion(changes[rel]?.kind == .added && copies.look(old) == nil ? .newFile : .unavailable) }
        }
    }

    /// Marks exactly what was on screen as read, so an edit that lands meanwhile still shows up.
    public func markRead(_ rel: String, shown: Data?) {
        queue.async { [self] in
            forgetOldPath(of: rel)
            removeCopy(rel)
            if let shown {
                known.insert(rel)
                keep(shown, of: rel)
            } else { known.remove(rel) }
            changes[rel] = nil
            evaluate(rel)
            publish([])
        }
    }
    /// From now on, this text is what was read.
    private func keep(_ shown: Data, of rel: String) {
        let path = root + "/" + rel
        var st = stat()
        let isThere = lstat(path, &st) == 0
        // What a link shows is another file, and that one may be a secret.
        if !isSecret(rel), !isThere || st.isFile {
            // Mostly the file is still like this. Then a clone takes no room.
            if isThere, copies.clone(rel, from: path) {
                if copies.read(rel, upTo: off_t(shown.count)) == shown { return }
                copies.remove(rel)
            }
            if copies.write(rel, shown) { return }
        }
        stamps[rel] = isThere && FileManager.default.contents(atPath: path) == shown ? Stamp(st) : .unknown
    }

    /// Gives the version that was last read, and keeps what comes back in its place. Nil changes nothing.
    func replaceCopy(of rel: String, _ body: @escaping (Data?) -> Data?) {
        queue.async { [self] in
            let old = changes[rel] != nil && moves[rel] == nil && copies.look(rel)?.isFile == true ? copies.read(rel, upTo: Self.maxCompareSize) : nil
            guard let new = body(old) else { return }
            if copies.write(rel, new) { stamps[rel] = nil; touched.insert(rel) }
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
        let now = find(rel)
        if case .unknown = now { return }
        removeCopy(rel)
        if case .file = now { known.insert(rel); keepCopy(rel) } else { known.remove(rel) }
        changes[rel] = nil
    }

    /// What is at a path now. Nobody can tell while its folder is closed to the app, or its disk was unplugged.
    private enum Found { case file(stat), nothing, unknown }
    private func find(_ rel: String) -> Found {
        var st = stat()
        if lstat(root + "/" + rel, &st) != 0 { return Self.isGone(errno) && lstat(root, &st) == 0 ? .nothing : .unknown }
        // A folder may have taken the place of the file, or a link the place of its folder. What is behind a link isn't part of this folder.
        return st.isFolder || isBehindLink(rel) ? .nothing : .file(st)
    }
    private static func isGone(_ error: Int32) -> Bool { error == ENOENT || error == ENOTDIR }
    private func isBehindLink(_ rel: String) -> Bool {
        var folder = rel.parentFolder, st = stat()
        while !folder.isEmpty {
            if lstat(root + "/" + folder, &st) == 0, st.isLink { return true }
            folder = folder.parentFolder
        }
        return false
    }
    private func isElsewhere(_ rel: String) -> Bool { var st = stat(); return lstat(root + "/" + rel, &st) == 0 && st.isLink || isBehindLink(rel) }

    // MARK: Copies

    private func isSecret(_ rel: String) -> Bool { Self.isSecret(rel) }

    /// Files that usually hold passwords or keys. Their text is never kept anywhere.
    public static func isSecret(_ path: String) -> Bool {
        let name = path.lastPart.lowercased()
        return name.hasPrefix(".env") || secretNames.contains(name) || secretEndings.contains { name.hasSuffix($0) } || strstr(path, ".envs/") != nil
    }
    private static let secretEndings = [".env", ".pem", ".key", ".p12", ".pfx", ".p8", ".ppk", ".jks", ".keystore", ".kdbx"]
    private static let secretNames: Set<String> = [
        "id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", ".npmrc", ".pypirc", ".netrc", "_netrc", ".pgpass", ".git-credentials", ".htpasswd",
        "credentials", "credentials.json", "secrets.yml", "secrets.yaml", "secrets.json", "secrets.toml",
    ]

    private func keepCopy(_ rel: String) {
        let file = root + "/" + rel
        var st = stat()
        guard lstat(file, &st) == 0 else { return }
        if !isSecret(rel), st.isFile {
            if copies.clone(rel, from: file) { return }
            // Another disk, or one that can’t do that: make real copies of small files, within a budget.
            if st.st_size <= 2_000_000, copied + Int(st.st_size) <= Self.maxCopyBudget, copies.copy(rel, from: file) { copied += Int(st.st_size); return }
        }
        stamps[rel] = Stamp(st)
    }

    private func removeCopy(_ rel: String) {
        stamps[rel] = nil
        if memory != nil { touched.insert(rel) }
        copies.remove(rel)
    }

    /// Cloning a whole folder is one call and over ten times faster than cloning its files.
    /// Folders holding anything that must not be copied are cloned piece by piece instead.
    private func keepCopies(_ scan: Scan) {
        var pending = [0]
        while let i = pending.popLast() {
            if isStopping { return }
            let f = scan.folders[i], dst = copies.path(f.rel)
            if !f.mixed, i != 0 {
                if System.cloneFolder(root + "/" + f.rel, dst) { continue }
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
        var s = Scan(), top = stat()
        if !start.isEmpty {
            // A file or a link took its place, or the place of a folder above it.
            if isBehindLink(start) { return s }
            if lstat(root + "/" + start, &top) == 0, !top.isFolder { s.files = [start]; return s }
        }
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
            if self.changes[rel] != before { self.publish([]) } else if self.isElsewhere(rel) { DispatchQueue.main.async { [weak self] in self?.onEditElsewhere?() } }
        }
    }

    /// Checks make up events here that the system only sends when it is very busy.
    func handle(_ events: [(path: String, what: FileEvent)]) {
        let before = changes
        (knownByLower, stampedByLower) = (nil, nil)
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
            let found = scan("")
            publishFirstList(found)
            look(found, nil)
            stopLock.lock(); firstList = nil; stopLock.unlock()
            return publish([""])
        }
        for rel in folders where !isCovered(rel, includingSelf: false) { compare(scan(rel), in: []) }
        compare(Scan(), in: folders)
    }

    /// Looks for changes in what a scan found, and for files in these folders that are gone, since those don't show up in a scan.
    private func compare(_ scan: Scan, in folders: Set<String>) {
        for f in scan.files where !unchangedOnDisk(f) { if isStopping { return }; evaluate(f) }
        // The list ends before some that are known.
        if scan.truncated { for f in known.subtracting(scan.files) where !isInsideIgnored(f) && !unchangedOnDisk(f) { if isStopping { return }; evaluate(f) } }
        if folders.isEmpty { return }
        var st = stat(), real = ["": true]
        func isReal(_ folder: String) -> Bool {
            if let known = real[folder] { return known }
            var st = stat()
            let answer = isReal(folder.parentFolder) && !(lstat(root + "/" + folder, &st) == 0 && st.isLink)
            real[folder] = answer
            return answer
        }
        let roots = folders.map { $0.isEmpty ? "" : $0 + "/" }
        func vanished(_ f: String) -> Bool {
            (folders.contains(f) || roots.contains { $0.isEmpty || f.hasPrefix($0) }) && (lstat(root + "/" + f, &st) != 0 || st.isFolder || !isReal(f.parentFolder))
        }
        let gone = known.filter(vanished) + changes.keys.filter { !known.contains($0) && vanished($0) }
        for f in gone { if isStopping { return }; evaluate(f) }
    }

    /// Cheap check: a copy has the size and date of its file.
    private func unchangedOnDisk(_ rel: String) -> Bool {
        guard changes[rel] == nil, known.contains(rel) else { return false }
        var a = stat(), b = stat()
        guard lstat(root + "/" + rel, &a) == 0, lstat(copies.path(rel), &b) == 0 else { return false }
        return Self.isUntouched(a, since: b)
    }
    /// Files from an archive can share an old date, whatever is in them. But they were put there after the copy was made.
    private static func isUntouched(_ file: stat, since copy: stat) -> Bool {
        Stamp(file) == Stamp(copy) && (file.changed.tv_sec, file.changed.tv_nsec) <= (copy.changed.tv_sec, copy.changed.tv_nsec)
    }

    /// How a path is written on disk, which may differ in capitals from how it was asked for.
    private static func spelling(_ rel: String, in folder: String) -> String {
        guard let found = System.spelling(folder + "/" + rel, last: rel.count) else { return rel }
        return found.lowercased() == rel.lowercased() ? found : rel // A file with two names may answer with the other one.
    }

    /// A path not seen before may be one we know, with other capitals. Returns false if the path isn't written like this on disk.
    private func learnSpelling(_ rel: String) -> Bool {
        if Self.spelling(rel, in: root) != rel { return false }
        if stampedByLower == nil { stampedByLower = Set(stamps.keys.map { $0.lowercased() }) }
        guard stampedByLower!.contains(rel.lowercased()) || copies.look(rel) != nil else { return true } // Simply new.
        if knownByLower == nil { knownByLower = Dictionary(known.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a }) }
        if let old = knownByLower?[rel.lowercased()], known.contains(old), Self.spelling(old, in: root) != old {
            known.remove(old)
            known.insert(rel)
            knownByLower?[rel.lowercased()] = rel
            stamps[rel] = stamps.removeValue(forKey: old)
            touched.formUnion([old, rel])
            changes[old] = nil
        }
        return true
    }

    private func evaluate(_ rel: String) {
        let path = root + "/" + rel
        var st = stat()
        var kind: Change.Kind?
        switch find(rel) {
        case .unknown: return
        case .nothing: if known.contains(rel) { kind = .deleted }
        case .file(let now):
            st = now
            if !known.contains(rel) {
                if !learnSpelling(rel) { changes[rel] = nil; return }
                // Made while its folder was being copied, so it is in the copy but nobody has read it.
                if !known.contains(rel) { removeCopy(rel) }
            }
            if let copy = copies.look(rel), copy.isFile, st.isFile {
                let isSmall = st.st_size <= Self.maxCompareSize
                if Self.isUntouched(st, since: copy) || !isSmall && Stamp(st) == Stamp(copy) { break }
                if st.st_size == copy.st_size, isSmall, FileManager.default.contentsEqual(atPath: path, andPath: copies.path(rel)) { copies.date(rel, like: st) } else { kind = .modified }
            } else if let stamp = copies.look(rel).map(Stamp.init) ?? stamps[rel] { // A link, for example.
                if stamp != Stamp(st) { kind = .modified }
            } else if known.contains(rel) || truncated {
                if Double(st.modified.tv_sec) + Double(st.modified.tv_nsec) / 1e9 > since { kind = .modified }
            } else { kind = .added }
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
        let same = MovedFiles.match(gone: gone.keys.reduce(into: [:]) { $0[$1] = stamp(copies.path($1)) }, new: new.keys.reduce(into: [:]) { $0[$1] = stamp(root + "/" + $1) })
        moves.merge(same) { a, _ in a }
        let found = Set(same.values)
        moves.merge(MovedFiles.find(gone: gone.keys.filter { !found.contains($0) }, new: new.keys.filter { same[$0] == nil }, old: { MovedFiles.read(copies.path($0)) }, now: { MovedFiles.read(root + "/" + $0) })) { a, _ in a }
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
