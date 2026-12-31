import AppKit
import ReaderCore

/// Comments for an agent.
extension ReaderWindow {
    @objc func writeNote() {
        if let note, note.popover.isShown { note.view.window?.makeFirstResponder(note.field); return } // Keep what is written there.
        let isLeft = oldCode.map { !$0.isHidden && window?.firstResponder === $0.textView } ?? false, side = isLeft ? oldCode! : code
        guard let path = current, let sel = side.selectedLines(beside: isLeft ? code.textView.rows : nil) else { notify(code.isPreviewing ? "Choose Show Source to comment on lines" : "Open a text file first"); return }
        func make(_ comment: String) -> AgentNote { AgentNote(path: path, first: sel.first, last: sel.last, code: sel.code, comment: comment, removed: sel.removed, commit: shownCommit?.short) }
        let n = NotePopover(place: make("").place, onCopy: { [weak self] in self?.copy(AgentNote.text([make($0)])); self?.notify("Copied. Paste it to your agent"); self?.used(.comment) },
                            onAdd: { [weak self] in
                                guard let self else { return }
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
