/// The files of a folder as they were last read, laid out like the folder itself.
///
/// Next to a few notes, this is all that the engine ever writes or deletes. Whole folders were cloned with the links in them, and
/// those lead to the person's own files. So the way to a copy goes from one folder to the next, and never through a link.
/// Not for more than one queue at a time.
final class Copies {
    let place: String
    /// Called with each link that was in the way and had to go. Its own copy, so to say.
    var onLink: ((_ rel: String, _ link: stat) -> Void)?
    /// The folder that was used last. Mostly the next copy is in there too.
    private var last: (rel: String, fd: Int32)?

    init(_ place: String) { self.place = place }
    deinit { close() }
    /// It opens what it needs again.
    func close() {
        if let last { _ = last.fd.closed }
        last = nil
    }

    // MARK: Looking

    func path(_ rel: String) -> String { rel.isEmpty ? place : place + "/" + rel }

    /// Nil if there is no copy. A folder in its place isn't one, but holds the copies of other files.
    func look(_ rel: String) -> stat? {
        var st = stat()
        return lstat(path(rel), &st) == 0 && !st.isFolder ? st : nil
    }

    /// The copy of a link leads to what the link itself leads to. Nil as well if that is too large, or no ordinary file.
    func read(_ rel: String, upTo limit: off_t) -> Data? {
        var st = stat()
        return stat(path(rel), &st) == 0 && st.isFile && st.st_size <= limit ? FileManager.default.contents(atPath: path(rel)) : nil
    }

    struct Count { var heavy: Set<String> = [], total: off_t = 0 }
    /// Finds the copies that are too much to keep, and what the others take.
    static func count(_ files: Set<String>, in place: String, maxFile: off_t, maxAll: off_t) -> Count {
        var c = Count(), st = stat(), real = ["": true]
        func isReal(_ folder: String) -> Bool {
            if let known = real[folder] { return known }
            var st = stat()
            let answer = isReal(folder.parentFolder) && lstat(place + "/" + folder, &st) == 0 && st.isFolder
            real[folder] = answer
            return answer
        }
        // Those near the top come first, as everywhere.
        for rel in files.sorted(by: { ($0.utf8.count, $0) < ($1.utf8.count, $1) }) where isReal(rel.parentFolder) && lstat(place + "/" + rel, &st) == 0 && st.isFile {
            if st.st_size > maxFile || c.total + st.st_size > maxAll { c.heavy.insert(rel) } else { c.total += st.st_size }
        }
        return c
    }

    // MARK: Writing and deleting

    /// A copy that takes no room. Not every disk can do that.
    func clone(_ rel: String, from file: String) -> Bool { make(rel) { System.clone(file, into: $0, as: $1) } }
    /// A real copy, with the file's date.
    func copy(_ rel: String, from file: String) -> Bool { make(rel) { System.copy(file, into: $0, as: $1) } }
    private func make(_ rel: String, _ body: (Int32, String) -> Bool) -> Bool { folder(of: rel, make: true).map { body($0, rel.lastPart) } ?? false }

    /// Takes the place of the copy that is there. If that fails, for example because the disk is full, the old one stays.
    func write(_ rel: String, _ data: Data) -> Bool {
        let new = place + ".new"
        unlink(new)
        let fd = open(new, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        if fd < 0 { return false }
        let isWritten = data.withUnsafeBytes { System.fill(fd, with: $0) }
        guard fd.closed, isWritten, let folder = folder(of: rel, make: true) else { unlink(new); return false }
        if renameat(AT_FDCWD, new, folder, rel.lastPart) == 0 { return true }
        remove(rel) // It may be locked.
        if renameat(AT_FDCWD, new, folder, rel.lastPart) == 0 { return true }
        unlink(new)
        return false
    }

    /// Gives a copy the date of its file, so that the next look at the two is a short one.
    func date(_ rel: String, like file: stat) {
        guard let folder = folder(of: rel, make: false) else { return }
        let fd = openat(folder, rel.lastPart, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        if fd >= 0 { _ = futimens(fd, [file.modified, file.modified]); _ = fd.closed }
    }

    func remove(_ rel: String) {
        guard let folder = folder(of: rel, make: false) else { return }
        if unlinkat(folder, rel.lastPart, 0) == 0 || errno != EPERM { return }
        // Files that are locked have locked copies.
        System.unlock(folder)
        let fd = openat(folder, rel.lastPart, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        if fd >= 0 { System.unlock(fd); _ = fd.closed }
        unlinkat(folder, rel.lastPart, 0)
    }

    /// Opens the folder that has the copy of a file. A link on the way belongs to a folder that was cloned whole. Now there is
    /// a folder in the place of that link, or nobody would ask. So the link goes.
    private func folder(of rel: String, make: Bool) -> Int32? {
        let parent = rel.parentFolder, how = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        if let last, last.rel == parent { return last.fd }
        close()
        if make { mkdir(place, 0o700) }
        var fd = open(place, how), here = ""
        for part in parent.split(separator: "/") where fd >= 0 {
            let name = String(part), above = fd
            here += here.isEmpty ? name : "/" + name
            fd = openat(above, name, how)
            if fd < 0 {
                var st = stat()
                if fstatat(above, name, &st, AT_SYMLINK_NOFOLLOW) == 0, st.isLink, unlinkat(above, name, 0) == 0 { onLink?(here, st) }
                if make, mkdirat(above, name, 0o700) == 0 { fd = openat(above, name, how) }
            }
            _ = above.closed
        }
        if fd < 0 { return nil }
        last = (parent, fd)
        return fd
    }
}

private extension Int32 {
    /// Closes an open file. False if what was written to it may not have arrived.
    var closed: Bool { close(self) == 0 }
}

extension stat {
    var isFile: Bool { st_mode & S_IFMT == S_IFREG }
    var isFolder: Bool { st_mode & S_IFMT == S_IFDIR }
    var isLink: Bool { st_mode & S_IFMT == S_IFLNK }
}

extension String {
    /// For paths inside the opened folder: "src/app" for "src/app/main.ts", and nothing for "main.ts".
    /// What Foundation has for this ends the program on Linux when a name has only one letter.
    public var parentFolder: String { utf8.lastIndex(of: UInt8(ascii: "/")).map { String(self[..<$0]) } ?? "" }
    /// "main.ts" for "src/app/main.ts".
    public var lastPart: String { utf8.lastIndex(of: UInt8(ascii: "/")).map { String(self[utf8.index(after: $0)...]) } ?? self }
    /// "ts" for "src/app/main.ts", in small letters. Nothing for ".env" and "Makefile".
    var fileEnding: String {
        let name = lastPart
        guard let dot = name.utf8.lastIndex(of: UInt8(ascii: ".")), dot > name.startIndex else { return "" }
        return name[name.utf8.index(after: dot)...].lowercased()
    }
}
