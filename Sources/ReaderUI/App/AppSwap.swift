import AppKit
import ReaderCore
import Security

/// Puts a new version of the app in the place of the old one.
enum AppSwap {
    /// What keeps the app from being replaced where it is.
    static func obstacle(at app: URL) -> Updater.Reason? {
        var disk = statfs()
        // macOS runs an app that was never moved from its download folder out of a hidden, read-only place.
        if statfs(app.path, &disk) != 0 || disk.f_flags & UInt32(MNT_RDONLY) != 0 || app.path.contains("/AppTranslocation/") { return .readOnly }
        // On disks with an older format, two folders can't change places in one step.
        let canSwap = (try? app.resourceValues(forKeys: [.volumeSupportsSwapRenamingKey]))?.volumeSupportsSwapRenaming == true
        return canSwap && access(app.path, W_OK) == 0 && access(app.deletingLastPathComponent().path, W_OK) == 0 ? nil : .notAllowed
    }

    /// A new version that waits, and the fingerprint it had when it was checked.
    struct Waiting { let app: URL, version: Version, print: Data }

    /// Unpacks a download on the same disk as the app. Nil unless it holds the version that was promised.
    static func unpack(_ zip: Data, id: String, version: Version, beside app: URL) -> Waiting? {
        let files = FileManager.default, own = URL(fileURLWithPath: Workspace.ownFolder("update")), place: URL
        func disk(_ u: URL) -> dev_t? { var s = stat(); return stat(u.path, &s) == 0 ? s.st_dev : nil }
        try? files.removeItem(at: own)
        guard (try? files.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        if disk(own) == disk(app) { place = own } else {
            guard let other = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { return nil }
            place = other
        }
        let packed = own.appendingPathComponent("new.zip"), out = place.appendingPathComponent("new")
        guard (try? zip.write(to: packed)) != nil, run("/usr/bin/ditto", ["-x", "-k", "--noqtn", packed.path, out.path]), let all = try? files.contentsOfDirectory(at: out, includingPropertiesForKeys: nil),
              case let apps = all.filter({ $0.pathExtension == "app" }), apps.count == 1, let print = fingerprint(of: apps[0], id: id, version: version) else {
            for u in [own, place] { try? files.removeItem(at: u) }
            return nil
        }
        try? files.removeItem(at: packed)
        settle(out)
        return Waiting(app: apps[0], version: version, print: print)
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

    /// Stands for the program and all its files. Nil unless this is the whole app, with every file as it was when it was signed.
    static func fingerprint(of app: URL, id: String, version: Version) -> Data? {
        var code: SecStaticCode?, info: CFDictionary?
        let how = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard self.version(of: app, id: id) == version, SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, how, nil) == errSecSuccess, SecCodeCopySigningInformation(code, [], &info) == errSecSuccess else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data
    }

    /// Both change places in one step, so there is never a moment without an app, or with half of one. The old one ends up where the new one was.
    static func swap(_ new: URL, with old: URL) -> Bool {
        guard renamex_np(new.path, old.path, UInt32(RENAME_SWAP)) == 0 else { return false }
        LSRegisterURL(old as CFURL, true) // So that Finder and the Dock know right away.
        return true
    }

    /// Opens the app as soon as this one has quit.
    static func reopen(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", #"i=0; while kill -0 "$1" 2>/dev/null && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done; exec /usr/bin/open "$2""#, "sh", "\(getpid())", app.path]
        try? p.run()
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        return (try? p.runToEnd()) != nil && p.terminationStatus == 0
    }
}
