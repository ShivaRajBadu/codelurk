import Foundation

/// Read-only questions to git. Never writes to the repository.
public enum Git {
    /// Calling /usr/bin/git on a Mac without developer tools pops up an installer, so look for a real one.
    private static let executable: String? = [
        "/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
        "/opt/homebrew/bin/git", "/usr/local/bin/git",
    ].first { FileManager.default.isExecutableFile(atPath: $0) }

    private static func run(_ folder: String, _ arguments: [String]) -> Data? {
        guard let executable else { return nil }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: executable)
        // A repository's own settings must not be able to start a program just because it was viewed.
        p.arguments = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", folder] + arguments
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    /// Everything that differs from the last commit, or nil if this isn't a git repository.
    public static func changes(root: String) -> [String: Change]? {
        guard let prefixData = run(root, ["rev-parse", "--show-prefix"]),
              let status = run(root, ["status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames", "--", "."]) else { return nil }
        let prefix = String(decoding: prefixData, as: UTF8.self).trimmingCharacters(in: .newlines)
        var out: [String: Change] = [:]
        for entry in status.split(separator: 0) where entry.count > 3 {
            let line = String(decoding: entry, as: UTF8.self), code = line.prefix(2)
            var path = String(line.dropFirst(3))
            guard path.hasPrefix(prefix), !path.hasSuffix("/") else { continue }
            path.removeFirst(prefix.count)
            var st = stat()
            let exists = lstat(root + "/" + path, &st) == 0
            if exists, st.st_mode & S_IFMT == S_IFDIR { continue } // A nested repository
            let kind: Change.Kind = !exists ? .deleted : code == "??" || code.contains("A") ? .added : .modified
            if !exists, code.contains("A") { continue } // Added, then deleted, and never committed
            let date = exists ? Date(timeIntervalSince1970: Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1e9) : .distantPast
            out[path] = Change(kind: kind, date: date)
        }
        return out
    }

    /// The file as it was in the last commit.
    public static func committed(root: String, path: String) -> Data? {
        run(root, ["cat-file", "blob", "HEAD:./" + path])
    }
}
