import Foundation

/// Read-only questions to git. Never writes to the repository.
///
/// A folder can bring its own git settings, and those can name programs to start. Looking at a folder must not run
/// anything from it, so every command goes through `run`, which turns off each way that could happen.
public enum Git {
    /// Calling /usr/bin/git on a Mac without developer tools pops up an installer, so look for a real one.
    private static let executable: String? = [
        "/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
        "/opt/homebrew/bin/git", "/usr/local/bin/git",
    ].first { FileManager.default.isExecutableFile(atPath: $0) }

    /// Where git keeps the state of the repository or worktree that a folder belongs to, without running git.
    static func folder(of root: String) -> String? {
        var place = root
        while true {
            let path = (place == "/" ? "" : place) + "/.git"
            var st = stat()
            if lstat(path, &st) == 0 {
                let found = st.st_mode & S_IFMT == S_IFDIR ? path : pointer(path)
                return found.flatMap { f in lstat(f + "/HEAD", &st) == 0 ? f : nil }
            }
            if place == "/" || place.isEmpty { return nil }
            place = (place as NSString).deletingLastPathComponent
        }
    }
    /// Whether a folder is a second working copy of a repository, made with `git worktree`.
    static func isWorktree(_ folder: String) -> Bool { pointer(folder + "/.git")?.contains("/worktrees/") ?? false }

    /// In a worktree or submodule, `.git` is a small file that says where the real folder is.
    private static func pointer(_ path: String) -> String? {
        var st = stat()
        guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size < 10_000, let data = FileManager.default.contents(atPath: path) else { return nil }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("gitdir: ") else { return nil }
        let to = String(text.dropFirst(8)), full = to.hasPrefix("/") ? to : (path as NSString).deletingLastPathComponent + "/" + to
        guard let real = realpath(full, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    private static let safeSettings = [
        "core.fsmonitor=false", "core.hooksPath=/dev/null",
        // Without this, a folder laid out like a bare repository would count as one.
        "safe.bareRepository=explicit",
        "log.showSignature=false", "gpg.program=/usr/bin/false", "gpg.ssh.program=/usr/bin/false", "gpg.x509.program=/usr/bin/false",
        "diff.autoRefreshIndex=false",
    ]

    /// Settings from the shell that started the app could point git at another repository, so only harmless ones stay.
    private static var environment: [String: String] {
        var e = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") || ["GIT_EXEC_PATH", "GIT_CONFIG_GLOBAL", "GIT_CONFIG_SYSTEM", "GIT_CONFIG_NOSYSTEM"].contains($0.key) }
        // Never fetch what a partial copy of a repository is missing. No kind of connection is allowed.
        e["GIT_NO_LAZY_FETCH"] = "1"
        e["GIT_ALLOW_PROTOCOL"] = "none"
        e["GIT_TERMINAL_PROMPT"] = "0"
        e["GIT_OPTIONAL_LOCKS"] = "0"
        e["LC_ALL"] = "C"
        // An app started from Finder isn't told where Homebrew keeps programs, such as the one for Git LFS.
        e["PATH"] = (e["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin"
        return e
    }

    /// Runs git in a folder. Nil means it failed, or that the folder isn't in a repository.
    /// - Parameter readsFiles: For commands that look at the files themselves. Git passes those through filters, such as the
    ///   one for Git LFS. Filters that the folder defines are switched off; the person's own stay on, unless they fail.
    static func run(_ folder: String, _ arguments: [String], readsFiles: Bool = false) -> Data? {
        if !readsFiles { return execute(folder, arguments, [:]) }
        func withFilters(from trusted: Set<String>) -> Data? {
            var extra: [String: String] = [:]
            // Exits with an error when there are none.
            let found = execute(folder, ["config", "--show-scope", "--name-only", "-z", "--get-regexp", "^filter\\."], [:]).map { $0.split(separator: 0).map { String(decoding: $0, as: UTF8.self) } } ?? []
            var settings: [(String, String)] = []
            for i in stride(from: 0, to: found.count - 1, by: 2) where !trusted.contains(found[i]) {
                guard let dot = found[i + 1].lastIndex(of: ".") else { continue }
                let filter = String(found[i + 1][..<dot])
                settings += [(filter + ".clean", ""), (filter + ".smudge", ""), (filter + ".process", ""), (filter + ".required", "false")]
            }
            // Not with -c, which would misread a filter name that contains "=".
            extra["GIT_CONFIG_COUNT"] = "\(settings.count)"
            for (i, (key, value)) in settings.enumerated() { extra["GIT_CONFIG_KEY_\(i)"] = key; extra["GIT_CONFIG_VALUE_\(i)"] = value }
            return execute(folder, arguments, extra)
        }
        return withFilters(from: ["global", "system"]) ?? withFilters(from: [])
    }

    private static func execute(_ folder: String, _ arguments: [String], _ extra: [String: String]) -> Data? {
        guard let executable else { return nil }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = ["--no-optional-locks", "--no-pager"] + safeSettings.flatMap { ["-c", $0] } + ["-C", folder] + arguments
        p.environment = environment.merging(extra) { $1 }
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
              // Repositories inside this one bring settings of their own, and are left out below anyway.
              let status = run(root, ["status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames", "--ignore-submodules=all", "--", "."], readsFiles: true) else { return nil }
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
