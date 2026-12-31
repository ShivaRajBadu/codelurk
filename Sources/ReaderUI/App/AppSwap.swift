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
        return access(app.path, W_OK) == 0 && access(app.deletingLastPathComponent().path, W_OK) == 0 ? nil : .notAllowed
    }

    /// Unpacks a download on the same disk as the app. Nil unless it holds the version that was promised.
    static func unpack(_ zip: Data, id: String, version: Version, beside app: URL) -> URL? {
        let files = FileManager.default, own = URL(fileURLWithPath: Workspace.ownFolder("update")), place: URL
        func disk(_ u: URL) -> dev_t? { var s = stat(); return stat(u.path, &s) == 0 ? s.st_dev : nil }
        try? files.removeItem(at: own)
        guard (try? files.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        if disk(own) == disk(app) { place = own } else {
            guard let other = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { return nil }
            place = other
        }
        let packed = own.appendingPathComponent("new.zip"), out = place.appendingPathComponent("new")
        guard (try? zip.write(to: packed)) != nil, run("/usr/bin/ditto", ["-x", "-k", packed.path, out.path]), let all = try? files.contentsOfDirectory(at: out, includingPropertiesForKeys: nil),
              case let apps = all.filter({ $0.pathExtension == "app" }), apps.count == 1, isGenuine(apps[0], id: id, version: version) else {
            for u in [own, place] { try? files.removeItem(at: u) }
            return nil
        }
        try? files.removeItem(at: packed)
        return apps[0]
    }

    /// The version of the app at a place. Read from disk each time, since Bundle remembers what was there before.
    static func version(of app: URL, id: String) -> Version? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")), let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == id else { return nil }
        return (info["CFBundleShortVersionString"] as? String).flatMap(Version.init)
    }

    /// Whether this is the whole app, with every file as it was when it was signed.
    static func isGenuine(_ app: URL, id: String, version: Version) -> Bool {
        var code: SecStaticCode?
        let how = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return self.version(of: app, id: id) == version && SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess && code.map { SecStaticCodeCheckValidity($0, how, nil) } == errSecSuccess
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
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
