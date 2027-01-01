/// One version of a file, as git names it.
struct Stored: Equatable {
    /// What kind of file it is, such as "100644" for an ordinary one.
    let mode: String
    let id: String
    /// Another repository inside this one. Git only notes which of its commits belongs here.
    var isModule: Bool { mode == "160000" }

    init?(mode: Substring, id: Substring) {
        if mode.allSatisfy({ $0 == "0" }) { return nil }
        self.mode = String(mode)
        self.id = String(id)
    }
}

/// What a version of a file holds, or why it can't be shown.
public enum FileContents { case data(Data), missing, tooLarge(Int), lost }

/// Which files differ, and what each version holds.
extension Git {
    /// The app doesn't show larger files.
    public static let maxFileSize = 20_000_000

    private struct Entry {
        let path: String
        let old: Stored?, new: Stored?
        /// The earlier name of a renamed file.
        var from: String?
        /// The file may be back to what it was, although git lists it.
        var isUnsure = false
    }

    // MARK: Between commits

    static func inCommit(_ root: String, _ commit: Commit, _ job: Job?) -> [String: Change]? {
        differences(root, commit.parent, commit.hash, job).map { all in
            var changes: [String: Change] = [:]
            for e in all { changes[e.path] = Change(kind: e.old == nil && e.from == nil ? .added : e.new == nil ? .deleted : .modified, date: commit.date, movedFrom: e.from, earlier: e.old, later: e.new) }
            return changes
        }
    }

    /// What differs between two commits, in the opened folder only. Without an old one, everything is new.
    private static func differences(_ root: String, _ old: String?, _ new: String, _ job: Job?) -> [Entry]? {
        guard isHash(new), old.map(isHash) != false else { return nil }
        func ask(_ renames: String) -> Data? {
            run(root, ["diff-tree", "-r", "-z", "--raw", renames, "-l1000", "--relative", "--no-ext-diff", "--no-textconv", "--ignore-submodules=none", "--no-commit-id"] + (old.map { [$0, new] } ?? ["--root", new]) + ["--"], job: job)
        }
        // Finding renames needs the contents, which a partial copy of a repository may not have.
        guard let data = ask("-M") ?? ask("--no-renames") else { return nil }
        let all = parts(data)
        var out: [Entry] = [], i = 0
        while i + 1 < all.count {
            let f = all[i].dropFirst().split(separator: " ") // ":100644 100644 <id> <id> M"
            let isRename = f.last?.hasPrefix("R") == true, last = i + (isRename ? 2 : 1)
            guard f.count == 5, last < all.count else { return nil }
            out.append(Entry(path: all[last], old: Stored(mode: f[0], id: f[2]), new: Stored(mode: f[1], id: f[3]), from: isRename ? all[i + 1] : nil))
            i = last + 1
        }
        return out
    }

    // MARK: On disk

    /// How the files on disk differ from a commit, or from the last one. Files that git doesn't know yet count as new.
    static func onDisk(_ root: String, _ prefix: String, since base: String?, _ job: Job?) -> [String: Change]? {
        guard let status = status(root, prefix, job) else { return nil }
        var files: [String: Entry] = [:], renamed: [String: String] = [:]
        // First what was committed since then, and on top of it what wasn't.
        if let base, base != status.head {
            // A branch without a commit has nothing in it, and git has a name for that.
            let nothing = base.count == 40 ? "4b825dc642cb6eb9a060e54bf8d69288fbee4904" : "6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321"
            guard let committed = differences(root, base, status.head ?? nothing, job) else { return nil }
            for e in committed {
                files[e.path] = Entry(path: e.path, old: e.from == nil ? e.old : nil, new: e.new)
                if let from = e.from { files[from] = Entry(path: from, old: e.old, new: nil); renamed[e.path] = from }
            }
        }
        var edited: Set<String> = []
        for e in status.files {
            // A file can be in here twice: taken out of git, and still on disk.
            let known = files[e.path]
            files[e.path] = Entry(path: e.path, old: known == nil ? e.old : known!.old, new: e.new, isUnsure: known != nil || e.isUnsure)
            edited.insert(e.path)
        }
        for path in unchanged(root, files.values.filter(\.isUnsure), job) { files[path] = nil }

        var changes: [String: Change] = [:]
        for (path, e) in files where e.old != nil || e.new != nil {
            var st = stat()
            let isThere = lstat(root + "/" + path, &st) == 0
            let date = e.new != nil && isThere ? Date(timeIntervalSince1970: Double(st.modified.tv_sec) + Double(st.modified.tv_nsec) / 1e9) : .distantPast
            // Git can leave files out of the folder on purpose, and doesn't count those as deleted.
            let isOnlyInGit = e.new?.isModule == true || (!isThere && !edited.contains(path))
            changes[path] = Change(kind: e.old == nil ? .added : e.new == nil ? .deleted : .modified, date: date, earlier: e.old, later: isOnlyInGit ? e.new : nil)
        }
        func join(_ pairs: [String: String]) {
            for (path, from) in pairs {
                guard let new = changes[path], let old = changes[from], new.kind == .added, old.kind == .deleted else { continue }
                changes[path] = Change(kind: .modified, date: new.date, movedFrom: from, earlier: old.earlier, later: new.later)
                changes[from] = nil
            }
        }
        join(renamed)
        join(moved(root, changes, job))
        return changes
    }

    /// The current commit, and every file that isn't as it was there.
    private static func status(_ root: String, _ prefix: String, _ job: Job?) -> (head: String?, files: [Entry])? {
        // Repositories inside this one bring settings of their own, so they aren't looked into.
        guard let data = run(root, ["status", "--porcelain=v2", "--branch", "--no-ahead-behind", "-z", "--untracked-files=all", "--no-renames", "--ignore-submodules=all", "--", "."], readsFiles: true, job: job) else { return nil }
        var head: String?, files: [Entry] = [], doubtful: Set<String> = []
        for line in parts(data) {
            var path = "", old: Stored?, new: Stored?, isUnsure = false
            switch line.first {
            case "#":
                let name = "# branch.oid "
                if line.hasPrefix(name), isHash(String(line.dropFirst(name.count))) { head = String(line.dropFirst(name.count)) }
                continue
            case "1": // 1 XY sub modeInHead modeStaged modeOnDisk idInHead idStaged path
                let f = line.split(separator: " ", maxSplits: 8)
                guard f.count == 9 else { continue }
                (old, new, path) = (Stored(mode: f[3], id: f[6]), Stored(mode: f[5], id: ""), String(f[8]))
                if f[1] == ".D", emptyFiles.contains(String(f[6])), path.hasPrefix(prefix) { doubtful.insert(String(path.dropFirst(prefix.count))) }
                isUnsure = !f[1].contains(".") // Staged, and edited again after that
            case "u": // u XY sub mode1 mode2 mode3 modeOnDisk id1 id2 id3 path, where 2 is the current commit
                let f = line.split(separator: " ", maxSplits: 10)
                guard f.count == 11 else { continue }
                (old, new, path) = (Stored(mode: f[4], id: f[8]), Stored(mode: f[6], id: ""), String(f[10]))
                isUnsure = true
            case "?": (new, path) = (Stored(mode: "?", id: ""), String(line.dropFirst(2)))
            default: continue
            }
            // A path that ends with a slash is another repository inside this one.
            if path.hasSuffix("/") || !path.hasPrefix(prefix) || old?.isModule == true || new?.isModule == true { continue }
            files.append(Entry(path: String(path.dropFirst(prefix.count)), old: old, new: new, isUnsure: isUnsure))
        }
        // After `git add -N` and deleting the file, git says that the last commit has an empty one. It may never have had any.
        let all = Array(doubtful)
        for start in stride(from: 0, to: head == nil ? 0 : all.count, by: 500) {
            guard let there = run(root, ["ls-tree", "-z", "--name-only", head!, "--"] + all[start..<min(start + 500, all.count)], job: job) else { return nil }
            doubtful.subtract(parts(there))
        }
        return (head, doubtful.isEmpty ? files : files.filter { !doubtful.contains($0.path) })
    }
    /// How git names a file without content, in both kinds of repositories.
    private static let emptyFiles: Set<String> = ["e69de29bb2d1d6434b8b29ae775ad8c2e48c5391", "473a0f4c3be8a93681a267e3b1e9a7dcda1185436fe141f7749120a303721813"]

    /// Whether git keeps other repositories in the opened folder. Looking into them would use settings of theirs.
    static func hasModules(_ root: String, _ job: Job?) -> Bool {
        guard let list = run(root, ["ls-files", "--stage", "-z", "--", "."], job: job) else { return false }
        return list.withUnsafeBytes { all in all.starts(with: "160000 ".utf8) || all.count > 8 && memmem(all.baseAddress!, all.count, "\0160000 ", 8) != nil }
    }

    /// Of the files that git lists, those that hold exactly what they did, such as an edit that was undone.
    private static func unchanged(_ root: String, _ files: [Entry], _ job: Job?) -> [String] {
        var links: [(path: String, id: String)] = [], ordinary = links, out: [String] = []
        lazy var countsModes = oneLine(run(root, ["config", "--type=bool", "core.fileMode"], job: job)) != "false"
        for e in files {
            guard let old = e.old, let new = e.new, new.mode == "?" || new.mode == old.mode else { continue }
            var st = stat()
            if old.mode == "120000" { links.append((e.path, old.id)) }
            // Reading a pipe would wait forever.
            else if lstat(root + "/" + e.path, &st) == 0, st.st_mode & S_IFMT == S_IFREG {
                // About a file it was told to forget, git doesn't say whether it became a program, or stopped being one.
                if new.mode == "?", (st.st_mode & 0o100 != 0) != (old.mode == "100755"), countsModes { continue }
                ordinary.append((e.path, old.id))
            }
        }
        if !links.isEmpty {
            let texts = small(root, links.map(\.id), job)
            for l in links { if let to = linkTarget(root + "/" + l.path), to == texts[l.id] { out.append(l.path) } }
        }
        for start in stride(from: 0, to: ordinary.count, by: 500) {
            let some = ordinary[start..<min(start + 500, ordinary.count)]
            // Git works this out, so that line endings count the way they do in a commit.
            guard let data = run(root, ["hash-object", "--"] + some.map(\.path), readsFiles: true, job: job) else { continue }
            let ids = String(decoding: data, as: UTF8.self).split(separator: "\n")
            if ids.count == some.count { for (f, id) in zip(some, ids) where id == f.id { out.append(f.path) } }
        }
        return out
    }

    /// Deleted files that are now somewhere else: the old path for each new one. Git itself only finds those that were committed.
    private static func moved(_ root: String, _ changes: [String: Change], _ job: Job?) -> [String: String] {
        func paths(_ kind: Change.Kind) -> [String] { changes.filter { $0.value.kind == kind && $0.value.later == nil && !Workspace.isSecret($0.key) }.keys.sorted() }
        let new = paths(.added), gone = paths(.deleted).filter { changes[$0]!.earlier!.mode.hasPrefix("100") }.prefix(MovedFiles.maxFiles)
        if gone.isEmpty || new.isEmpty { return [:] }
        let texts = small(root, gone.map { changes[$0]!.earlier!.id }, job)
        return MovedFiles.find(gone: Array(gone), new: new, old: { texts[changes[$0]!.earlier!.id] }, now: { MovedFiles.read(root + "/" + $0) })
    }

    // MARK: Contents

    /// The version that a listed file is compared with.
    public static func earlier(root: String, _ change: Change) -> Workspace.Baseline {
        guard let stored = change.earlier else { return .newFile }
        if case .data(let d) = contents(root, stored) { return .content(d) }
        return .unavailable
    }

    /// The later version of a listed file. Nil when that is simply the file on disk.
    public static func later(root: String, _ rel: String, _ change: Change) -> FileContents? {
        if change.kind == .deleted { return .missing }
        if let stored = change.later { return contents(root, stored) }
        // Git compares where a link leads, and not what is there.
        return linkTarget(root + "/" + rel).map { .data($0) }
    }

    private static func contents(_ root: String, _ v: Stored) -> FileContents {
        if v.isModule { return .data(Data("Subproject commit \(v.id)\n".utf8)) }
        guard isHash(v.id) else { return .lost }
        if let data = run(root, ["cat-file", "blob", v.id], most: maxFileSize) { return .data(data) }
        guard let size = oneLine(run(root, ["cat-file", "-s", v.id])).flatMap({ Int($0) }), size > maxFileSize else { return .lost }
        return .tooLarge(size)
    }

    /// Several small files at once. Large ones are left out.
    private static func small(_ root: String, _ ids: [String], _ job: Job?) -> [String: Data] {
        func ask(_ option: String, _ ids: [String]) -> Data? { run(root, ["cat-file", option + "=%(objectname) %(objectsize)"], input: Data(ids.map { $0 + "\n" }.joined().utf8), job: job) }
        var total = 0
        let sizes = ask("--batch-check", ids).map { String(decoding: $0, as: UTF8.self).split(separator: "\n") } ?? []
        let wanted = sizes.compactMap { l -> String? in
            let f = l.split(separator: " ")
            guard f.count == 2, let size = Int(f[1]), size <= MovedFiles.maxSize, total + size <= MovedFiles.maxTotal else { return nil }
            total += size
            return String(f[0])
        }
        guard !wanted.isEmpty, let data = ask("--batch", wanted) else { return [:] }
        // For each: a line with its name and size, its bytes, and a line ending.
        var out: [String: Data] = [:], at = data.startIndex
        while let end = data[at...].firstIndex(of: 10) {
            let f = String(decoding: data[at..<end], as: UTF8.self).split(separator: " ")
            guard f.count == 2, let size = Int(f[1]), data.endIndex - end > size + 1 else { break }
            out[String(f[0])] = data[(end + 1)..<(end + 1 + size)]
            at = end + size + 2
        }
        return out
    }

    private static func linkTarget(_ path: String) -> Data? { (try? FileManager.default.destinationOfSymbolicLink(atPath: path)).map { Data($0.utf8) } }

    /// A file as a commit has it: what git keeps, and its path from the top of the repository. Nil if it isn't there.
    static func file(_ root: String, _ rel: String, in commit: String, _ job: Job?) -> (stored: Stored, path: String)? {
        guard let data = run(root, ["ls-tree", "-z", "--full-name", commit, "--", rel], job: job), let entry = parts(data).first, let tab = entry.firstIndex(of: "\t") else { return nil }
        let f = entry[..<tab].split(separator: " ") // "100644 blob <id>", then a tab and the path
        guard f.count == 3, f[1] != "tree", let stored = Stored(mode: f[0], id: f[2]) else { return nil }
        return (stored, String(entry[entry.index(after: tab)...]))
    }
}
