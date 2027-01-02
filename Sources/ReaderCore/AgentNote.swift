/// A comment on some lines, written so a coding agent can find and act on it.
public struct AgentNote: Equatable, Codable {
    public private(set) var path: String
    public private(set) var first: Int
    public private(set) var last: Int
    /// Empty if there was too much of it.
    public private(set) var code: String
    public private(set) var comment: String
    /// The selected lines no longer exist, so `first` is only where they used to be.
    public let removed: Bool
    /// The short name of the commit the lines come from, if they aren't those on disk.
    public let commit: String?
    /// What was chosen, if it is less than its line: “format” at column 10.
    public private(set) var part: String?
    static let maxLines = 40, maxDeletedLines = 200, maxSize = 20_000

    public init(path: String, first: Int, last: Int, code: String, comment: String, removed: Bool, commit: String? = nil) {
        self.path = path; self.first = first; self.last = last; self.comment = comment; self.removed = removed; self.commit = commit
        // The agent can open the file itself, and a long selection would only fill its context. Deleted lines it can't look up.
        let lines = code.components(separatedBy: "\n")
        if removed { self.code = String(lines.prefix(Self.maxDeletedLines).joined(separator: "\n").prefix(Self.maxSize)) } else { self.code = lines.count <= Self.maxLines && code.utf8.count <= Self.maxSize ? code : "" }
    }

    private func with(_ change: (inout AgentNote) -> Void) -> AgentNote { var new = self; change(&new); return new }
    /// The same lines with something to say about them.
    public func saying(_ comment: String) -> AgentNote { with { $0.comment = comment } }
    public func about(_ part: String?) -> AgentNote { with { $0.part = part } }
    /// Only says where.
    public var withoutCode: AgentNote { with { ($0.code, $0.part) = ("", nil) } }
    /// The same lines further up or down, or in a file that has another name by now.
    func moved(to line: Int, in path: String? = nil) -> AgentNote { with { ($0.first, $0.last, $0.path) = (line, line + last - first, path ?? self.path) } }
    /// Whether both are about the same lines, whatever is said about them.
    public func isSame(as other: AgentNote) -> Bool { saying("").about(nil) == other.saying("").about(nil) }

    public var place: String { (removed ? "\(path) (deleted lines near \(first))" : first == last ? "\(path):\(first)" : "\(path):\(first)-\(last)") + (commit.map { " in commit \($0)" } ?? "") }

    /// The place, and the words there. Nobody can hide anything in it.
    public var spot: String { (place + (part.map { " (\($0))" } ?? "")).visible }

    /// What was said comes first, since agents show only the first line of something long.
    private func text(quotes: Bool) -> String {
        let said = comment.trimmed(lineEnds: true)
        // In a terminal, a name that begins with ! or / would be a command.
        let isPlain = spot.first.map { $0.isLetter || $0.isNumber || "._".contains($0) } ?? true
        var parts = said.isEmpty ? [(isPlain ? "" : "./") + spot] : [said, spot]
        if quotes, !code.isEmpty {
            // Longer than any in the code, so that nothing in there can end it.
            var run = 0, most = 2
            for c in code.utf8 { run = c == 96 ? run + 1 : 0; most = max(most, run) }
            let fence = String(repeating: "`", count: most + 1)
            // What the person can't see shouldn't speak to the agent.
            parts.append(fence + "\n" + HiddenCharacters.readable(code) + "\n" + fence)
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
