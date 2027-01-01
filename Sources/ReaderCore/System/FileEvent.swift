// Everything the core needs from the system it runs on. Each system has a file of its own next to this one, with the same
// `FolderWatcher`, `FileWatcher` and `System`.

/// What happened at a path, as far as the system says.
struct FileEvent: OptionSet {
    let rawValue: Int
    static let created = FileEvent(rawValue: 1), renamed = FileEvent(rawValue: 2), removed = FileEvent(rawValue: 4)
    static let isFolder = FileEvent(rawValue: 8)
    /// Something inside changed, but not everything was reported.
    static let lookInside = FileEvent(rawValue: 16)
    /// The watched folder itself was moved or deleted.
    static let rootChanged = FileEvent(rawValue: 32)
}

extension System {
    /// Everything that can be read from an open file, up to a limit. Nil if that fails.
    static func contents(of fd: Int32, upTo limit: Int) -> Data? {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
        while data.count < limit {
            let n = read(fd, &buffer, min(buffer.count, limit - data.count))
            if n == 0 { break }
            if n > 0 { data.append(buffer, count: n) } else if errno != EINTR { return nil }
        }
        return data
    }
    /// Writes all of it. False if that fails, for example because the disk is full.
    static func fill(_ fd: Int32, with bytes: UnsafeRawBufferPointer) -> Bool {
        var done = 0
        while done < bytes.count {
            let n = write(fd, bytes.baseAddress! + done, bytes.count - done)
            if n > 0 { done += n } else if n == 0 || errno != EINTR { return false }
        }
        return true
    }

    /// A real copy of a file, with its date. Into an open folder in which nothing has this name.
    static func copy(_ from: String, into folder: Int32, as name: String) -> Bool { make(from, folder, name, pour) }

    /// Makes a file from another one that is open too. It gets the date of that one.
    static func make(_ from: String, _ folder: Int32, _ name: String, _ fill: (Int32, Int32) -> Bool) -> Bool {
        var st = stat()
        let a = open(from, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        if a < 0 { return false }
        defer { close(a) }
        guard fstat(a, &st) == 0, st.isFile else { return false }
        let b = openat(folder, name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        if b < 0 { return false }
        let isDone = fill(a, b) && futimens(b, [st.modified, st.modified]) == 0
        close(b)
        if !isDone { unlinkat(folder, name, 0) }
        return isDone
    }
}
