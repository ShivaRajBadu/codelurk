import Foundation

/// One commit, as shown in lists.
public struct Commit: Equatable {
    public let hash: String, short: String
    /// The commit it is compared with. Nil for the very first one, and where the history was cut off.
    let parent: String?
    public let author: String
    public let date: Date
    public let subject: String
    /// The AI agent that helped, if the commit says so.
    public let agent: String?

    public static func == (a: Commit, b: Commit) -> Bool { a.hash == b.hash }

    static let format = "%H%x00%h%x00%P%x00%an%x00%ae%x00%at%x00%s%x00%b"
    static let fields = 8

    init?(_ f: ArraySlice<String>) {
        guard f.count == Self.fields, Git.isHash(f[f.startIndex]) else { return nil }
        let i = f.startIndex
        hash = f[i]
        short = f[i + 1]
        parent = f[i + 2].split(separator: " ").first.map(String.init)
        author = f[i + 3]
        date = Date(timeIntervalSince1970: Double(f[i + 5]) ?? 0)
        subject = f[i + 6]
        agent = Agent.name(author: "\(author) <\(f[i + 4])>", message: f[i + 7])
    }
}

/// AI agents that sign the commits they help with, as an author or in a line such as "Co-Authored-By: Claude <…>".
enum Agent {
    /// How each one signs. A first name alone isn't enough: people are called Claude, Devin and Jules too.
    private static let signs: [(name: String, sign: NSRegularExpression)] = [
        ("Claude", #"<(noreply|claude)@anthropic\.com>|\bclaude\[bot\]|^claude( code)?$"#),
        ("Copilot", #"\bcopilot\b"#),
        ("Cursor", #"cursoragent|^cursor( agent)?$"#),
        ("Codex", #"^[^<]*\bcodex\b|<(codex|noreply)@openai\.com>"#),
        ("Gemini", #"^[^<]*\bgemini\b|<gemini[^@>]*@google\.com>"#),
        ("Devin", #"devin-ai|^devin ai\b"#),
        ("Aider", #"\baider\b"#),
        ("Jules", #"google-labs-jules"#),
    ].map { ($0, try! NSRegularExpression(pattern: $1, options: .caseInsensitive)) }

    static func name(author: String, message: String) -> String? {
        let mark = "co-authored-by:"
        let helpers = message.split(whereSeparator: \.isNewline).filter { $0.count > mark.count && $0.prefix(mark.count).lowercased() == mark }
        for person in [author] + helpers.map({ $0.dropFirst(mark.count).trimmingCharacters(in: .whitespaces) }) {
            let all = NSRange(person.startIndex..., in: person)
            if let found = signs.first(where: { $0.sign.firstMatch(in: person, range: all) != nil }) { return found.name }
        }
        return nil
    }
}

extension Git {
    /// How many commits a list shows.
    public static let maxCommits = 2_000

    /// Only what git itself gave us, so nothing can be mistaken for an option or a file.
    static func isHash(_ s: String) -> Bool { [40, 64].contains(s.utf8.count) && s.utf8.allSatisfy { $0 &- 48 < 10 || $0 &- 97 < 6 } }

    /// The answer in pieces, for commands that end each piece with a zero.
    static func parts(_ data: Data) -> [String] { data.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) } }

    /// An answer of one line.
    static func oneLine(_ data: Data?) -> String? {
        guard let data, let s = String(data: data, encoding: .utf8) else { return nil }
        let first = s.hasSuffix("\n") ? String(s.dropLast()) : s
        return first.isEmpty ? nil : first
    }

    private static func log(_ root: String, _ arguments: [String], _ job: Job?) -> Data? {
        run(root, ["log", "--root", "--no-show-signature", "--no-ext-diff", "--no-textconv", "--no-color", "--encoding=UTF-8", "-z", "--format=" + Commit.format] + arguments, job: job)
    }

    /// The newest commits of the current branch. One more than `maxCommits` when there are more.
    public static func commits(root: String, job: Job? = nil) -> [Commit]? {
        guard let data = log(root, ["--max-count=\(maxCommits + 1)", "HEAD", "--"], job) else { return nil }
        let all = parts(data)
        return stride(from: 0, to: all.count - Commit.fields + 1, by: Commit.fields).compactMap { Commit(all[$0..<($0 + Commit.fields)]) }
    }

    static func commit(root: String, _ hash: String, job: Job? = nil) -> Commit? {
        guard isHash(hash), let data = log(root, ["--no-walk", hash, "--"], job) else { return nil }
        return Commit(parts(data).prefix(Commit.fields))
    }

    /// The commits that touched a file, also under its earlier names, with the name it had in each. The name is nil where
    /// the file was outside the opened folder.
    /// - Parameter other: A commit to start from as well, for a file that is shown as it was there.
    public static func history(root: String, _ rel: String, from other: Commit? = nil, job: Job? = nil) -> [(commit: Commit, path: String?)]? {
        guard let prefix = prefix(root, job), let data = log(root, ["--follow", "-M", "--name-status", "--no-relative", "--max-count=\(maxCommits + 1)", "HEAD"] + (other.map { [$0.hash] } ?? []) + ["--", rel], job) else { return nil }
        let all = parts(data)
        var out: [(commit: Commit, path: String?)] = [], path = prefix + rel, i = 0
        while i + Commit.fields <= all.count {
            let commit = Commit(all[i..<(i + Commit.fields)])
            i += Commit.fields
            // Then what happened to the file: a letter and its name. A renamed file has both names.
            if i + 1 < all.count, all[i].hasPrefix("\n") {
                i += all[i].hasPrefix("\nR") || all[i].hasPrefix("\nC") ? 2 : 1
                path = i < all.count ? all[i] : path
                i += 1
            }
            if let commit { out.append((commit, path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil)) }
        }
        return out
    }

    /// The opened folder's place inside its repository: empty, or ending with a slash.
    static func prefix(_ root: String, _ job: Job?) -> String? {
        run(root, ["rev-parse", "--show-prefix"], job: job).map { oneLine($0) ?? "" }
    }
}
