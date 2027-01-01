import AppKit
import ReaderCore

/// How many lines changed in a file, for the list of changes.
struct LineCount {
    /// What was counted. The number stays on screen until a newer one is ready.
    let change: Change
    /// Nil if there is nothing to count, as in a picture or a very large file.
    var added: Int?, removed: Int?
}

/// Counts changed lines for the files in view, one at a time, so the list never waits for it.
final class LineCounter {
    /// Larger files aren't worth the work.
    static let maxSize = 2_000_000
    private var waiting: [String] = [], isBusy = false, id = 0

    func forget() { id += 1; waiting = []; isBusy = false }

    /// - Parameter count: Counts one file, on any queue, and calls back on the main queue.
    func ask(_ rel: String, _ count: @escaping (String, @escaping () -> Void) -> Void) {
        if waiting.contains(rel) { return }
        waiting.append(rel)
        next(count)
    }
    private func next(_ count: @escaping (String, @escaping () -> Void) -> Void) {
        guard !isBusy, !waiting.isEmpty else { return }
        isBusy = true
        let id = id
        count(waiting.removeFirst()) { [weak self] in
            guard let self, id == self.id else { return }
            self.isBusy = false
            self.next(count)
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

extension ReaderWindow {
    /// Called for each file that comes into view in the list.
    func countLines(_ rel: String) {
        lineCounter.ask(rel) { [weak self] rel, done in
            guard let self, let change = self.changes[rel], let root = self.workspace?.root else { done(); return }
            let ignoringSpaces = Settings.ignoreSpaces.value
            func finish(_ c: LineCount) { DispatchQueue.main.async { [weak self] in self?.sidebar.setCount(c, for: rel); done() } }
            var st = stat()
            if !self.isOneCommit, stat(root + "/" + rel, &st) == 0, st.st_size > LineCounter.maxSize { finish(LineCount(change: change)); return }
            self.versions(rel) { earlier, later in
                DispatchQueue.global(qos: .utility).async {
                    var new: Data?
                    switch later {
                    case .data(let d)?: new = d
                    case .missing?: new = Data()
                    case .tooLarge?, .lost?: break
                    case nil:
                        var st = stat()
                        if stat(root + "/" + rel, &st) != 0 { new = Data() } else if st.st_mode & S_IFMT == S_IFREG { new = FileManager.default.contents(atPath: root + "/" + rel) }
                    }
                    finish(LineCounter.lines(change, earlier, new, ignoringSpaces: ignoringSpaces))
                }
            }
        }
    }
    func forgetCounts() { lineCounter.forget(); sidebar.forgetCounts() }

    /// Marks only the change at the cursor, or the one jumped to last.
    @objc func markChangeRead() {
        guard let current, changes[current] != nil, !isLoading, comparison == .lastRead, let workspace else { return }
        guard case .content(let shown) = code.document.marking, !code.isPreviewing, changes[current]?.kind == .modified, changes[current]?.movedFrom == nil else { markRead(); return }
        guard let place = code.sheet.changeAtCursor else { notify("Click the change first"); return }
        let id = generation
        workspace.markChangeRead(current, line: Int(place.line), isOld: place.kind == .removed, shown: shown, ignoringSpaces: Settings.ignoreSpaces.value) { [weak self] result in
            guard let self else { return }
            if case .marked = result { self.forgetCounts(); if self.current == current { self.reload() }; return }
            guard id == self.generation else { return }
            switch result {
            case .marked: break
            case .wholeFile: self.markRead()
            case .notPossible: self.notify("This change can’t be marked alone. Press ⌘K to mark the file")
            }
        }
    }
}
