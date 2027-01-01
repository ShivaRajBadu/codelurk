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

    public var place: String { (removed ? "\(path) (deleted lines near \(first))" : first == last ? "\(path):\(first)" : "\(path):\(first)-\(last)") + (commit.map { " in commit \($0)" } ?? "") }

    public var text: String {
        var parts = [place]
        if !code.isEmpty {
            var fence = "```"
            while code.contains(fence) { fence += "`" }
            parts.append(fence + "\n" + code + "\n" + fence)
        }
        let c = comment.trimmed(lineEnds: true)
        if !c.isEmpty { parts.append(c) }
        return parts.joined(separator: "\n")
    }

    public static func text(_ notes: [AgentNote]) -> String {
        if notes.count == 1 { return notes[0].text + "\n" }
        return "Please address these \(notes.count) review comments:\n\n" + notes.enumerated().map { "\($0 + 1). \($1.text)" }.joined(separator: "\n\n") + "\n"
    }
}
