import Foundation

/// What the code is compared with.
public enum Comparison: Equatable {
    case lastRead, lastCommit
    /// Everything since the current branch left the main one.
    case branchStart(name: String)
    /// On the main branch itself: everything its remote copy doesn't have.
    case notPushed(name: String)
    case since(Commit)
    /// What one commit changed. Both versions come from git, so the files on disk don't matter.
    case only(Commit)

    var commit: Commit? { switch self { case .since(let c), .only(let c): return c; default: return nil } }
}

extension Git {
    /// More changed files than this are counted but not listed.
    public static let maxChanges = 5_000

    public struct Difference {
        /// What was compared in the end. After a checkout, "since the branch started" can mean something else.
        public let comparison: Comparison
        public let changes: [String: Change]
        /// How many files changed in all, which can be more than are listed.
        public let total: Int
        /// The history was cut off before this commit, so everything in it looks new.
        public var isCutOff = false
        /// There are repositories inside this one, and edits in them aren't listed.
        public var hasModules = false
    }
    public enum Problem: Error { case notInstalled, notRepository, noAnswer, noStart, gone }

    /// Everything that differs, for any comparison except with the last read, which git knows nothing about.
    /// - Parameter checksHistory: Also look whether a commit is still part of the repository. Slow in a long history.
    public static func compare(root: String, _ comparison: Comparison, checksHistory: Bool = false, job: Job? = nil) -> Result<Difference, Problem> {
        if !isInstalled { return .failure(.notInstalled) }
        guard let prefix = prefix(root, job) else { return .failure(folder(of: root) == nil ? .notRepository : .noAnswer) }
        if let commit = comparison.commit, checksHistory, !isKept(root, commit.hash, job) { return .failure(.gone) }
        func answer(_ changes: [String: Change]?, _ comparison: Comparison) -> Result<Difference, Problem> {
            var hasModules = false
            if case .only = comparison {} else { hasModules = self.hasModules(root, job) }
            guard let changes else { return .failure(comparison.commit.map { !isKept(root, $0.hash, job) } == true ? .gone : .noAnswer) }
            if changes.count <= maxChanges { return .success(Difference(comparison: comparison, changes: changes, total: changes.count, hasModules: hasModules)) }
            let newest = changes.sorted { $0.value.date != $1.value.date ? $0.value.date > $1.value.date : $0.key < $1.key }.prefix(maxChanges)
            return .success(Difference(comparison: comparison, changes: Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) }), total: changes.count, hasModules: hasModules))
        }
        switch comparison {
        case .lastRead: return .failure(.noAnswer)
        case .lastCommit: return answer(onDisk(root, prefix, since: nil, job), comparison)
        case .since(let commit): return answer(onDisk(root, prefix, since: commit.hash, job), comparison)
        case .branchStart, .notPushed:
            guard let start = start(root, branch: branch(root, job), job) else { return .failure(.noStart) }
            return answer(onDisk(root, prefix, since: start.commit, job), start.comparison)
        case .only(let commit):
            return answer(inCommit(root, commit, job), comparison).map { d in
                var d = d
                d.isCutOff = commit.parent == nil && hasParent(root, commit.hash, job)
                return d
            }
        }
    }

    // MARK: Branches

    /// Where the opened folder stands in its repository.
    public struct Place: Equatable {
        /// Nil while no branch is checked out.
        public let branch: String?
        /// The short name of the current commit. Nil before the first one.
        public let commit: String?
        /// Comparing with where this branch started, if that can be told.
        public let start: Comparison?
    }

    /// Nil when the folder isn't in a repository.
    public static func place(root: String, job: Job? = nil) -> Place? {
        guard let name = run(root, ["branch", "--show-current"], job: job) else { return nil }
        let branch = oneLine(name)
        return Place(branch: branch, commit: oneLine(run(root, ["rev-parse", "--short", "--verify", "--quiet", "HEAD"], job: job)), start: start(root, branch: branch, job)?.comparison)
    }

    private static func branch(_ root: String, _ job: Job?) -> String? { oneLine(run(root, ["branch", "--show-current"], job: job)) }

    /// Finds the main branch, and the commit where the current one left it. On the main branch, its remote copy is used.
    private static func start(_ root: String, branch: String?, _ job: Job?) -> (comparison: Comparison, commit: String)? {
        let remote = "refs/remotes/origin/", local = "refs/heads/"
        let names = [remote + "HEAD", remote + "main", remote + "master", local + "main", local + "master"]
        guard let list = run(root, ["for-each-ref", "--format=%(refname) %(symref)"] + names, job: job) else { return nil }
        // The first of these only points to another one.
        let found = Dictionary(String(decoding: list, as: UTF8.self).split(separator: "\n").map { l in
            let s = l.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            return (s[0], s.count > 1 && !s[1].isEmpty ? s[1] : s[0])
        }) { $1 }
        guard let main = names.lazy.compactMap({ found[$0] }).first else { return nil }
        let isRemote = main.hasPrefix(remote), name = String(main.dropFirst((isRemote ? remote : local).count))
        if name == branch, !isRemote { return nil }
        guard let base = oneLine(run(root, ["merge-base", "HEAD", main], job: job)), isHash(base) else { return nil }
        return (name == branch ? .notPushed(name: name) : .branchStart(name: name), base)
    }

    /// Whether a commit is there and some branch still leads to it. After a rebase, the old commits are only left over.
    private static func isKept(_ root: String, _ hash: String, _ job: Job?) -> Bool {
        guard isHash(hash), let leftOver = run(root, ["rev-list", "--max-count=1", hash, "--not", "--all"], job: job) else {
            return run(root, ["cat-file", "-e", hash + "^{commit}"], job: job) != nil || job?.isCancelled == true
        }
        return leftOver.isEmpty
    }

    /// Whether a commit had one before it, even if that isn't here.
    static func hasParent(_ root: String, _ hash: String, _ job: Job?) -> Bool {
        guard isHash(hash), let raw = run(root, ["cat-file", "commit", hash], job: job) else { return false }
        return String(decoding: raw, as: UTF8.self).components(separatedBy: "\n\n")[0].contains("\nparent ")
    }
}
