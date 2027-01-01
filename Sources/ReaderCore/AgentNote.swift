/// A comment on some lines, written so a coding agent can find and act on it.
public struct AgentNote: Equatable, Codable {
    public let path: String
    public let first: Int
    public let last: Int
    /// Empty if there was too much of it.
    public let code: String
    public let comment: String
    /// The selected lines no longer exist, so `first` is only where they used to be.
    public let removed: Bool
    /// The short name of the commit the lines come from, if they aren't those on disk.
    public let commit: String?
    static let maxLines = 40, maxDeletedLines = 200, maxSize = 20_000

    public init(path: String, first: Int, last: Int, code: String, comment: String, removed: Bool, commit: String? = nil) {
        self.path = path; self.first = first; self.last = last; self.comment = comment; self.removed = removed; self.commit = commit
        // The agent can open the file itself, and a long selection would only fill its context. Deleted lines it can't look up.
        let lines = code.components(separatedBy: "\n")
        if removed { self.code = String(lines.prefix(Self.maxDeletedLines).joined(separator: "\n").prefix(Self.maxSize)) } else { self.code = lines.count <= Self.maxLines && code.utf8.count <= Self.maxSize ? code : "" }
    }

    /// The same lines with something to say about them.
    public func saying(_ comment: String) -> AgentNote { AgentNote(path: path, first: first, last: last, code: code, comment: comment, removed: removed, commit: commit) }

    /// Only says where.
    public var withoutCode: AgentNote { AgentNote(path: path, first: first, last: last, code: "", comment: comment, removed: removed, commit: commit) }
    /// The same lines further up or down.
    func moved(to line: Int) -> AgentNote { AgentNote(path: path, first: line, last: line + last - first, code: code, comment: comment, removed: removed, commit: commit) }

    public var place: String { (removed ? "\(path) (deleted lines near \(first))" : first == last ? "\(path):\(first)" : "\(path):\(first)-\(last)") + (commit.map { " in commit \($0)" } ?? "") }

    /// What was said comes first, since agents show only the first line of something long.
    private func text(quotes: Bool) -> String {
        var parts = [comment.trimmed(lineEnds: true), place].filter { !$0.isEmpty }
        if quotes, !code.isEmpty {
            var fence = "```"
            while code.contains(fence) { fence += "`" }
            parts.append(fence + "\n" + code + "\n" + fence)
        }
        return parts.joined(separator: "\n")
    }
    public var text: String { text(quotes: true) }

    public static func text(_ notes: [AgentNote]) -> String { text(notes) { _ in true }! }
    /// As much as fits: if need be without the code, which the agent can look up, and at last also without the deleted lines.
    public static func text(_ notes: [AgentNote], fits: (String) -> Bool) -> String? {
        for quotes in [{ _ in true }, { $0.removed || $0.commit != nil }, { _ in false }] as [(AgentNote) -> Bool] {
            let all = notes.map { $0.text(quotes: quotes($0)) }
            let text = all.count == 1 ? all[0] + "\n" : "Please address these \(all.count) review comments:\n\n" + all.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n\n") + "\n"
            if fits(text) { return text }
        }
        return nil
    }
}
