import AppKit
import ReaderCore

/// Comments for an agent.
extension ReaderWindow {
    @objc func writeNote() {
        guard let path = current, let sel = code.selectedLines() else { notify(code.isPreviewing ? "Choose Show Source to comment on lines" : "Open a text file first"); return }
        func make(_ comment: String) -> AgentNote { AgentNote(path: path, first: sel.first, last: sel.last, code: sel.code, comment: comment, removed: sel.removed) }
        note?.popover.close()
        let n = NotePopover(place: make("").place, onCopy: { [weak self] in self?.copy(AgentNote.text([make($0)])); self?.notify("Copied. Paste it to your agent") },
                            onAdd: { [weak self] in
                                guard let self else { return }
                                self.review.append(make($0))
                                self.notify("\(self.review.count) in review. Press ⇧⌘E to copy")
                            })
        note = n
        let place = code.selectionPlace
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
