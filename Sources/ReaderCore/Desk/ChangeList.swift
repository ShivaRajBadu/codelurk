/// The changed files in the order they are listed.
public struct ChangeList {
    /// Newest first, and then the files that nobody reads.
    public private(set) var files: [String] = []
    /// How many come before those that nobody reads.
    public private(set) var plainCount = 0
    /// Every folder with a change somewhere inside.
    public private(set) var folders: Set<String> = []

    public init() {}
    init(_ changes: [String: Change], root: String) {
        if changes.isEmpty { return }
        files = changes.keys.sorted { changes[$0]!.date != changes[$1]!.date ? changes[$0]!.date > changes[$1]!.date : $0 < $1 }
        let generated = GeneratedFiles(root: root), last = files.filter(generated.contains)
        if !last.isEmpty { let some = Set(last); files = files.filter { !some.contains($0) } + last }
        plainCount = files.count - last.count
        for path in files {
            var folder = path.parentFolder
            while !folder.isEmpty, folders.insert(folder).inserted { folder = folder.parentFolder }
        }
    }
}

/// How many lines changed in a file, for the list of changes.
public struct LineCount {
    /// What was counted. The number stays on screen until a newer one is ready.
    public let change: Change
    /// Nil if there is nothing to count, as in a picture or a very large file.
    public internal(set) var added: Int?, removed: Int?
}

/// Counts changed lines for the files in view, one at a time, so the list never waits for it.
final class LineCounter {
    /// Larger files aren't worth the work.
    static let maxSize = 2_000_000
    private var waiting: [String] = [], isBusy = false, id = 0

    func forget() { id += 1; waiting = []; isBusy = false }

    /// - Parameter count: Counts one file, on any queue, and calls back on the one that answers arrive on. What it gets then says
    ///   whether the number still counts.
    func ask(_ rel: String, _ count: @escaping (String, @escaping () -> Bool) -> Void) {
        if waiting.contains(rel) { return }
        waiting.append(rel)
        next(count)
    }
    private func next(_ count: @escaping (String, @escaping () -> Bool) -> Void) {
        guard !isBusy, !waiting.isEmpty else { return }
        isBusy = true
        let id = id
        count(waiting.removeFirst()) { [weak self] in
            guard let self, id == self.id else { return false }
            isBusy = false
            next(count)
            return true
        }
    }

    static func lines(_ change: Change, _ earlier: Workspace.Baseline?, _ later: Data?, ignoringSpaces: Bool) -> LineCount {
        var out = LineCount(change: change), old = SourceText("")
        switch earlier {
        case .content(let d)?: guard d.count <= maxSize, let t = SourceText(data: d) else { return out }; old = t
        case .newFile?: break
        case .unavailable?, nil: return out
        }
        guard let later, later.count <= maxSize, let new = SourceText(data: later) else { return out }
        let blocks = LineDiff.blocks(LineDiff.rows(old: old, new: new, ignoringSpaces: ignoringSpaces))
        out.added = blocks.reduce(0) { $0 + $1.new.count }
        out.removed = blocks.reduce(0) { $0 + $1.old.count }
        return out
    }
}
