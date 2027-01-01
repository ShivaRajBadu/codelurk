import AppKit
import ReaderCore

/// Comments for an agent.
extension ReaderWindow {
    @objc func writeNote() {
        if let note, note.popover.isShown { note.view.window?.makeFirstResponder(note.field); return } // Keep what is written there.
        let isLeft = oldCode.map { !$0.isHidden && window?.firstResponder === $0.textView } ?? false, side = isLeft ? oldCode! : code
        guard let path = current, let sel = side.selectedLines(beside: isLeft ? code.textView.rows : nil) else { notify(code.isPreviewing ? "Choose Show Source to comment on lines" : "Open a text file first"); return }
        func make(_ comment: String) -> AgentNote { AgentNote(path: path, first: sel.first, last: sel.last, code: sel.code, comment: comment, removed: sel.removed, commit: shownCommit?.short) }
        // The box takes a moment to close. By then the next comment may be for other lines, so it gets a box of its own.
        let n = NotePopover(place: make("").place, onCopy: { [weak self] in self?.note = nil; self?.copy(AgentNote.text([make($0)])); self?.notify("Copied. Paste it to your agent"); self?.used(.comment) },
                            onAdd: { [weak self] in
                                guard let self else { return }
                                self.note = nil
                                self.review.append(make($0))
                                self.notify("\(self.review.count) in review. Press ⇧⌘E to copy")
                                self.used(.comment)
                            })
        note = n
        let place = side.selectionPlace
        if window?.isVisible == true { n.popover.show(relativeTo: place.rect, of: place.view, preferredEdge: .maxY); n.view.window?.makeFirstResponder(n.field) }
    }
    @objc func copyReview() {
        guard !review.isEmpty else { return }
        copy(AgentNote.text(review))
        notify("Copied \(review.count) \(review.count == 1 ? "comment" : "comments"). Paste to your agent")
        review = []
    }

    func validateReview(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(writeNote): return !code.textView.rows.isEmpty
        case #selector(copyReview):
            item.title = review.isEmpty ? "Copy Review" : "Copy Review (\(review.count))"
            return !review.isEmpty
        default: return nil
        }
    }
}

/// Comments that weren't copied yet, kept for each folder. Nobody should have to write them twice, whatever closed the app.
enum SavedReviews {
    private struct Saved: Codable { let date: Date, notes: [AgentNote] }
    /// After this they would only be in the way.
    static let maxAge = 30 * 86_400.0
    private static func read(_ data: Data?, _ now: Date) -> Saved? {
        data.flatMap { try? PropertyListDecoder().decode(Saved.self, from: $0) }.flatMap { now.timeIntervalSince($0.date) < maxAge ? $0 : nil }
    }

    static func notes(for root: String, now: Date = Date()) -> [AgentNote] { read(Settings.reviews.value[root], now)?.notes ?? [] }
    static func set(_ all: [AgentNote], for root: String, now: Date = Date()) {
        // Lines from a file with secrets are never written anywhere, also if it was opened through a link.
        func isSecret(_ path: String) -> Bool {
            guard let real = realpath(root + "/" + path, nil) else { return Workspace.isSecret(path) }
            defer { free(real) }
            return Workspace.isSecret(path) || Workspace.isSecret(String(cString: real))
        }
        let notes = Tour.isPractice(root) ? [] : all.filter { !isSecret($0.path) }, before = Settings.reviews.value
        if notes == self.notes(for: root, now: now) { return }
        var new = before.filter { read($0.value, now) != nil }
        new[root] = notes.isEmpty ? nil : try? PropertyListEncoder().encode(Saved(date: now, notes: notes))
        Settings.reviews.value = new
    }
    static func forget(except open: [String]) { Settings.reviews.value = Settings.reviews.value.filter { open.contains($0.key) } }
    /// Removes those that are too old.
    static func clean(now: Date = Date()) {
        let all = Settings.reviews.value, left = all.filter { read($0.value, now) != nil }
        if left.count < all.count { Settings.reviews.value = left }
    }
}
