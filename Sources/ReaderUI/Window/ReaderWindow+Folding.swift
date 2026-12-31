import AppKit
import ReaderCore

/// Collapsing functions, classes and sections to their first line.
extension ReaderWindow {
    private var closed: Set<Fold> { current.flatMap { folds[$0] } ?? [] }

    /// The line the commands are about: the cursor's if it is on screen, or else the first one there.
    private var foldingLine: Int32? {
        let text = code.textView, visible = text.rowRange(in: text.visibleRect)
        guard !visible.isEmpty else { return nil }
        if text.showsCursorLine {
            let i = text.row(at: text.selectedRange().location)
            // A removed line belongs to the line above it.
            if visible.contains(i) { return text.rows[...i].last { $0.isCurrent || $0.kind == .gap }?.line }
        }
        return visible.first { text.rows[$0].isCurrent }.map { text.rows[$0].line }
    }

    @objc func collapse() {
        guard !isLoading, let line = foldingLine, let part = code.document.folding?.around(line, except: closed) else { notify("Click inside a function first"); return }
        set(closed.union([part.fold]), keep: part.fold.line)
    }
    @objc func expand() {
        // On its first line, or on the row in place of its lines.
        guard !isLoading, let line = foldingLine, let folding = code.document.folding,
              let part = folding.parts.filter({ closed.contains($0.fold) && $0.fold.line <= line && line <= $0.lines.upperBound + 1 }).first else { notify("Nothing is collapsed here"); return }
        set(closed.subtracting([part.fold]), keep: part.fold.line)
    }
    @objc func collapseAll() {
        guard !isLoading, let all = code.document.folding?.all, !all.isEmpty else { notify("Nothing to collapse in this file"); return }
        set(closed.union(all), keep: foldingLine.flatMap { l in code.document.folding?.parts.first { all.contains($0.fold) && $0.fold.line <= l && l <= $0.lines.upperBound + 1 }?.fold.line ?? l })
    }
    @objc func expandAll() {
        guard !isLoading else { return }
        set([], keep: foldingLine)
    }
    func toggle(_ fold: Fold) {
        guard !isLoading else { return }
        set(closed.symmetricDifference([fold]), keep: fold.line)
    }

    /// - Parameter line: Stays where it is on screen, or comes into view.
    private func set(_ new: Set<Fold>, keep line: Int32?) {
        guard let current else { return }
        code.endFinding() // It must not miss lines that go away now.
        folds[current] = new
        if let line, let row = code.textView.row(ofLine: line) {
            let text = code.textView, top = text.visibleRect.minY
            if top > 0 || text.y(ofRow: row) < top { code.nextAnchor = (line, max(0, text.y(ofRow: row) - top)) }
        }
        reload()
    }

    func validateFolding(_ item: NSMenuItem) -> Bool? {
        let isCode = !code.isPreviewing && !code.textView.rows.isEmpty
        switch item.action {
        case #selector(collapse), #selector(collapseAll): return isCode && code.document.folding?.parts.isEmpty == false
        case #selector(expand), #selector(expandAll): return isCode && !closed.isEmpty
        default: return nil
        }
    }
}
