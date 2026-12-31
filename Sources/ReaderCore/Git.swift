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
    static var isInstalled: Bool { executable != nil }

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

    /// One of the folders that hold a working copy of the same repository.
    public struct Worktree {
        public let path: String
        /// Nil while no branch is checked out there.
        public let branch: String?
        public let commit: String
        /// The one that the opened folder is in.
        public let isHere: Bool
    }
    /// All working copies that are still there. Nil outside a repository.
    public static func worktrees(root: String, job: Job? = nil) -> [Worktree]? {
        guard let data = run(root, ["worktree", "list", "--porcelain", "-z"], job: job) else { return nil }
        var found: [(path: String, branch: String?, commit: String)] = []
        // For each: "worktree <path>", "HEAD <commit>", "branch <name>" or "detached", and more that doesn't matter here.
        for record in parts(data).split(separator: "") {
            func value(_ name: String) -> String? { record.first { $0.hasPrefix(name + " ") }.map { String($0.dropFirst(name.count + 1)) } }
            guard let path = value("worktree"), let commit = value("HEAD"), access(path, F_OK) == 0 else { continue }
            found.append((path, value("branch").map { $0.hasPrefix("refs/heads/") ? String($0.dropFirst(11)) : $0 }, commit))
        }
        // One worktree can be inside another, so the closest counts.
        let here = found.map(\.path).filter { root == $0 || root.hasPrefix($0 + "/") }.max { $0.count < $1.count }
        return found.map { Worktree(path: $0.path, branch: $0.branch, commit: $0.commit, isHere: $0.path == here) }
    }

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
        // A file can be called "*.txt" or ":(top)x". Names mean only themselves.
        e["GIT_LITERAL_PATHSPECS"] = "1"
        e["LC_ALL"] = "C"
        // An app started from Finder isn't told where Homebrew keeps programs, such as the one for Git LFS.
        e["PATH"] = (e["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin"
        return e
    }

    /// Lets go of a question when its answer is no longer needed.
    public final class Job {
        private let lock = NSLock()
        private var cancelled = false
        public init() {}
        public func cancel() { lock.lock(); cancelled = true; lock.unlock() }
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    }

    /// How long to wait for an answer, in seconds. Replaced in tests.
    static var patience = 30.0

    /// Runs git in a folder. Nil means it failed, took too long, or that the folder isn't in a repository.
    /// - Parameters:
    ///   - readsFiles: For commands that look at the files themselves. Git passes those through filters, such as the
    ///     one for Git LFS. Filters that the folder defines are switched off; the person's own stay on, unless they fail.
    ///   - input: What git reads from its standard input.
    ///   - most: The longest answer to accept, in bytes.
    static func run(_ folder: String, _ arguments: [String], readsFiles: Bool = false, input: Data? = nil, most: Int = 200_000_000, job: Job? = nil) -> Data? {
        let end = Date().addingTimeInterval(patience)
        if !readsFiles { return execute(folder, arguments, [:], input, most, end, job) }
        func withFilters(from trusted: Set<String>) -> Data? {
            var extra: [String: String] = [:]
            // Exits with an error when there are none.
            let found = execute(folder, ["config", "--show-scope", "--name-only", "-z", "--get-regexp", "^filter\\."], [:], nil, most, end, job).map { $0.split(separator: 0).map { String(decoding: $0, as: UTF8.self) } } ?? []
            var settings: [(String, String)] = []
            for i in stride(from: 0, to: found.count - 1, by: 2) where !trusted.contains(found[i]) {
                guard let dot = found[i + 1].lastIndex(of: ".") else { continue }
                let filter = String(found[i + 1][..<dot])
                settings += [(filter + ".clean", ""), (filter + ".smudge", ""), (filter + ".process", ""), (filter + ".required", "false")]
            }
            // Not with -c, which would misread a filter name that contains "=".
            extra["GIT_CONFIG_COUNT"] = "\(settings.count)"
            for (i, (key, value)) in settings.enumerated() { extra["GIT_CONFIG_KEY_\(i)"] = key; extra["GIT_CONFIG_VALUE_\(i)"] = value }
            return execute(folder, arguments, extra, input, most, end, job)
        }
        return withFilters(from: ["global", "system"]) ?? withFilters(from: [])
    }

    private static func execute(_ folder: String, _ arguments: [String], _ extra: [String: String], _ input: Data?, _ most: Int, _ end: Date, _ job: Job?) -> Data? {
        guard let executable, job?.isCancelled != true else { return nil }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = ["--no-optional-locks", "--no-pager"] + safeSettings.flatMap { ["-c", $0] } + ["-C", folder] + arguments
        p.environment = environment.merging(extra) { $1 }
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        let into = input.map { _ in Pipe() }
        if let into { p.standardInput = into }
        guard (try? p.run()) != nil else { return nil }
        if let input, let into {
            let handle = into.fileHandleForWriting
            // Git may stop reading early. By default, writing on would then end the app.
            _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
            DispatchQueue.global(qos: .userInitiated).async { try? handle.write(contentsOf: input); try? handle.close() }
        }
        let fd = out.fileHandleForReading.fileDescriptor
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            if job?.isCancelled == true || Date() > end || data.count > most { p.terminate(); return nil }
            var ready = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            if poll(&ready, 1, 50) <= 0 { continue }
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }
}
