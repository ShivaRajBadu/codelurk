import AppKit
import ReaderCore
import Security

/// Puts a new version of the app in the place of the old one.
enum AppSwap {
    /// What keeps the app from being replaced where it is.
    static func obstacle(at app: URL) -> Updater.Reason? {
        // In these, macOS would ask the person for permission, in the moment they quit. So it doesn't even look.
        let place = app.path.lowercased(), home = NSHomeDirectory().lowercased()
        if ["desktop", "documents", "downloads", "library/mobile documents"].contains(where: { place.hasPrefix("\(home)/\($0)/") }) { return .readOnly }
        var disk = statfs()
        // macOS runs an app that was never moved from its download folder out of a hidden, read-only place.
        if statfs(app.path, &disk) != 0 || disk.f_flags & UInt32(MNT_RDONLY) != 0 || app.path.contains("/AppTranslocation/") { return .readOnly }
        // Disks for Windows don't know which files are programs, so there every file is one. What is unpacked on them never
        // looks like what was signed.
        if access(app.path + "/Contents/Info.plist", X_OK) == 0 { return .notAllowed }
        return access(app.path, W_OK) == 0 && access(app.deletingLastPathComponent().path, W_OK) == 0 ? nil : .notAllowed
    }

    /// How the names of the folders begin in which new versions are unpacked and wait.
    static let ownFolders = "update"

    /// A new version that waits, and what stands for all its files.
    struct Waiting {
        let app: URL, version: Version, contents: String
        /// The folder that was made for it, which can go with everything in it.
        var place: URL { app.deletingLastPathComponent().deletingLastPathComponent() }
    }

    /// Unpacks a download on the same disk as the app. Nil unless that works, and it holds what was promised.
    static func unpack(_ zip: Data, id: String, version: Version, contents: String, beside app: URL) -> Waiting? {
        let files = FileManager.default, own = URL(fileURLWithPath: Workspace.ownFolder(ownFolders + "-" + UUID().uuidString)), place: URL
        func disk(_ u: URL) -> dev_t? { var s = stat(); return stat(u.path, &s) == 0 ? s.st_dev : nil }
        guard (try? files.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        if disk(own) == disk(app) { place = own } else {
            guard let other = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { return nil }
            place = other
        }
        let packed = own.appendingPathComponent("new.zip"), out = place.appendingPathComponent("new")
        guard (try? zip.write(to: packed)) != nil, run("/usr/bin/ditto", ["-x", "-k", "--noqtn", packed.path, out.path]), let all = try? files.contentsOfDirectory(at: out, includingPropertiesForKeys: nil),
              case let apps = all.filter({ $0.pathExtension == "app" }), apps.count == 1, isReal(apps[0], id: id, version: version, contents: contents) else {
            for u in [own, place] { try? files.removeItem(at: u) }
            return nil
        }
        try? files.removeItem(at: packed)
        settle(out)
        return Waiting(app: apps[0], version: version, contents: contents)
    }

    /// The same app on the disk of this one, for only there they can change places.
    static func beside(_ app: URL, _ other: URL) -> URL? {
        var a = stat(), b = stat()
        if stat(app.path, &a) == 0, stat(other.path, &b) == 0, a.st_dev == b.st_dev { return other }
        guard let place = try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { return nil }
        let copy = place.appendingPathComponent(other.lastPathComponent)
        if (try? FileManager.default.copyItem(at: other, to: copy)) != nil { return copy }
        try? FileManager.default.removeItem(at: place)
        return nil
    }

    /// Waits until a folder is really on the disk. Otherwise parts of it could be missing after a power cut.
    private static func settle(_ folder: URL) {
        for name in ((try? FileManager.default.subpathsOfDirectory(atPath: folder.path)) ?? []) + [""] {
            let fd = open(folder.path + "/" + name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            if fd < 0 { continue }
            fsync(fd)
            if name.isEmpty { _ = fcntl(fd, F_FULLFSYNC) } // The disk writes out all it was given so far.
            close(fd)
        }
    }

    /// The version of the app at a place. Read from disk each time, since Bundle remembers what was there before.
    static func version(of app: URL, id: String) -> Version? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")), let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == id else { return nil }
        return (info["CFBundleShortVersionString"] as? String).flatMap(Version.init)
    }

    /// Whether this is what was published, down to the last byte, and macOS takes it for a whole app.
    static func isReal(_ app: URL, id: String, version: Version, contents: String) -> Bool {
        var code: SecStaticCode?
        let how = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard self.version(of: app, id: id) == version, Release.sum(of: app) == contents, SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, how, nil) == errSecSuccess
    }

    private static func aside(_ new: URL) -> URL { new.deletingLastPathComponent().appendingPathComponent("old") }
    /// Puts each one where the other one is. If that fails, all is as it was.
    static func swap(_ new: URL, with old: URL) -> Bool {
        let aside = aside(new).path, folder = new.deletingLastPathComponent().path
        // Both change places in one step, so there is never a moment without an app, or with half of one.
        if renamex_np(new.path, old.path, UInt32(RENAME_SWAP)) != 0 {
            // Disks with an older format can't do that, and macOS 15 was seen to refuse it although two steps were fine.
            guard rename(old.path, aside) == 0 else { return false }
            guard rename(new.path, old.path) == 0 else { rename(aside, old.path); return false }
            rename(aside, new.path)
        }
        // If another program looks for an app in that very moment, macOS 26 can keep the wrong one in mind. Then the name leads
        // everybody to the one that was there before, until that one is renamed, or the folder around a name. Both is done here,
        // where nobody notices.
        if rename(folder, folder + "-") == 0 { rename(folder + "-", folder) }
        if rename(new.path, aside) == 0 { rename(aside, new.path) }
        return true
    }
    /// What to do after a swap that didn't work. If the two got stuck halfway, the one that was there goes back.
    /// - Parameter version: That of the one that was there.
    /// - Returns: False if not even that is possible. Then nothing may be thrown away, for these are the only copies there are.
    static func isUndone(_ new: URL, with old: URL, id: String, version: Version) -> Bool {
        guard !FileManager.default.fileExists(atPath: old.path), let mine = [aside(new), new].first(where: { self.version(of: $0, id: id) == version }) else { return true }
        return rename(mine.path, old.path) == 0
    }
    /// So that Finder and the Dock know right away. Only once all is in its place, for now several services look at it.
    static func tellSystem(_ app: URL) { LSRegisterURL(app as CFURL, true) }

    /// Whether the program in there starts on this Mac. The first time, macOS looks at it closely, which takes half a second and
    /// sometimes several. Now nobody has to wait for that any more.
    static func starts(_ app: URL) -> Bool {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")), let name = info["CFBundleExecutable"] as? String else { return false }
        return run(app.appendingPathComponent("Contents/MacOS/" + name).path, [Release.canYouStart], limit: 30)
    }

    /// Opens the app as soon as this one has quit.
    static func reopen(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", #"i=0; while kill -0 "$1" 2>/dev/null && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done; exec /usr/bin/open "$2""#, "sh", "\(getpid())", app.path]
        try? p.run()
    }

    /// - Parameter limit: After so many seconds it is stopped.
    private static func run(_ tool: String, _ arguments: [String], limit: Double = 600) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        DispatchQueue.global().asyncAfter(deadline: .now() + limit) { [weak p] in if let p, p.isRunning { p.terminate() } }
        return (try? p.runToEnd()) != nil && p.terminationStatus == 0
    }
}
