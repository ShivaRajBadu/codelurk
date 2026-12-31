import Foundation

/// A comment on some lines, written so a coding agent can find and act on it.
public struct AgentNote: Equatable {
    public let path: String
    public let first: Int
    public let last: Int
    public let code: String
    public let comment: String
    /// The selected lines no longer exist, so `first` is only where they used to be.
    public let removed: Bool
    /// The short name of the commit the lines come from, if they aren't those on disk.
    public let commit: String?
    static let maxLines = 40

    public init(path: String, first: Int, last: Int, code: String, comment: String, removed: Bool, commit: String? = nil) {
        self.path = path; self.first = first; self.last = last; self.code = code; self.comment = comment; self.removed = removed; self.commit = commit
    }

    public var place: String { (removed ? "\(path) (deleted lines near \(first))" : first == last ? "\(path):\(first)" : "\(path):\(first)-\(last)") + (commit.map { " in commit \($0)" } ?? "") }

    public var text: String {
        var parts = [place]
        let lines = code.components(separatedBy: "\n")
        // The agent can open the file itself; long selections would only fill its context.
        if lines.count <= Self.maxLines || removed {
            var fence = "```"
            while code.contains(fence) { fence += "`" }
            parts.append(fence + "\n" + lines.prefix(200).joined(separator: "\n") + "\n" + fence)
        }
        let c = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !c.isEmpty { parts.append(c) }
        return parts.joined(separator: "\n")
    }

    public static func text(_ notes: [AgentNote]) -> String {
        if notes.count == 1 { return notes[0].text + "\n" }
        return "Please address these \(notes.count) review comments:\n\n" + notes.enumerated().map { "\($0 + 1). \($1.text)" }.joined(separator: "\n\n") + "\n"
    }
}
