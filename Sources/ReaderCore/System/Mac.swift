#if os(macOS)
import CoreServices

/// Reports what happens anywhere inside some folders.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onEvents: ([(path: String, what: FileEvent)]) -> Void

    /// Call `stop` when done: until then it keeps itself alive.
    init?(_ folders: [String], on queue: DispatchQueue, _ onEvents: @escaping ([(path: String, what: FileEvent)]) -> Void) {
        self.onEvents = onEvents
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: { UnsafeRawPointer(Unmanaged<FolderWatcher>.fromOpaque($0!).retain().toOpaque()) },
            release: { Unmanaged<FolderWatcher>.fromOpaque($0!).release() }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            let me = Unmanaged<FolderWatcher>.fromOpaque(info!).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as! [String]
            me.onEvents(zip(list, UnsafeBufferPointer(start: flags, count: count)).map { ($0, FolderWatcher.event($1)) })
        }
        stream = FSEventStreamCreate(nil, callback, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.15,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot))
        guard let stream else { return nil }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    private static func event(_ flags: FSEventStreamEventFlags) -> FileEvent {
        var e: FileEvent = []
        for (flag, what) in [(kFSEventStreamEventFlagItemCreated, FileEvent.created), (kFSEventStreamEventFlagItemRenamed, .renamed), (kFSEventStreamEventFlagItemRemoved, .removed),
                             (kFSEventStreamEventFlagItemIsDir, .isFolder), (kFSEventStreamEventFlagMustScanSubDirs, .lookInside), (kFSEventStreamEventFlagRootChanged, .rootChanged)]
        where flags & FSEventStreamEventFlags(flag) != 0 { e.insert(what) }
        return e
    }

    /// Nothing to do here: folders are watched with everything inside.
    func add(_ folder: String) {}

    /// Call this on the queue.
    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}

/// Watches one file, whatever else is going on.
final class FileWatcher {
    private let source: DispatchSourceFileSystemObject

    /// Nil if there is no ordinary file. `onChange` gets true if the file is no longer the one at this path.
    init?(_ path: String, on queue: DispatchQueue, _ onChange: @escaping (_ me: FileWatcher, _ isGone: Bool) -> Void) {
        // Opening a pipe would wait for its other end and stop everything here, so never wait.
        let fd = open(path, O_EVTONLY | O_NONBLOCK)
        if fd < 0 { return nil }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { close(fd); return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename], queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in if let self { onChange(self, !self.source.data.isDisjoint(with: [.delete, .rename])) } }
        source.resume()
    }
    func stop() { source.cancel() }
    deinit { source.cancel() }
}

enum System {
    /// Calling /usr/bin/git on a Mac without developer tools pops up an installer, so look for a real one.
    static let whereGitIs = "It comes with Apple’s Command Line Tools."
    static let gitPlaces = ["/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git", "/opt/homebrew/bin/git", "/usr/local/bin/git"]

    /// A copy of a whole folder that takes no room. Only works on one APFS disk.
    static func cloneFolder(_ from: String, _ to: String) -> Bool { clonefile(from, to, UInt32(CLONE_NOFOLLOW)) == 0 }
    /// The same for a file, into an open folder in which nothing has this name.
    static func clone(_ from: String, into folder: Int32, as name: String) -> Bool { clonefileat(AT_FDCWD, from, folder, name, UInt32(CLONE_NOFOLLOW)) == 0 }
    /// Fills one open file with what is in another.
    static func pour(_ from: Int32, _ to: Int32) -> Bool { fcopyfile(from, to, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 }
    /// Takes the lock off a file or folder that is open.
    static func unlock(_ fd: Int32) { fchflags(fd, 0) }

    /// How the end of a path is written on disk, which may differ in capitals from how it was asked for. Nil if there is nothing.
    static func spelling(_ path: String, last count: Int) -> String? {
        let fd = open(path, O_EVTONLY | O_NONBLOCK | O_SYMLINK)
        if fd < 0 { return nil }
        defer { close(fd) }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return fcntl(fd, F_GETPATH, &buffer) == 0 ? String(String(cString: buffer).suffix(count)) : nil
    }

    /// Writing to a program that stopped reading would otherwise end the app.
    static func allowBrokenPipe(_ fd: Int32) { _ = fcntl(fd, F_SETNOSIGPIPE, 1) }
    /// For starting a program without a terminal, and with no open files but those in this list.
    static func separate(_ files: inout posix_spawn_file_actions_t?) -> Int16 { Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT) }
}

extension stat {
    var modified: timespec { st_mtimespec }
    /// When anything about it changed last, such as its text, its name or its rights. Nobody can set that to an older date.
    var changed: timespec { st_ctimespec }
}
#endif
