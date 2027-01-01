/// Collapsing functions, classes and sections to their first line, and showing lines that were left out.
extension Desk {
    var closed: Set<Fold> { current.flatMap { folds[$0] } ?? [] }

    /// The line the commands are about: the cursor's if it is on screen, or else the first one there.
    private var foldingLine: Int32? {
        let visible = rowsOnScreen, rows = sheet.rows
        guard !visible.isEmpty else { return nil }
        if sheet.showsCursorLine {
            let i = sheet.row(at: sheet.selection.lowerBound)
            // A removed line belongs to the line above it.
            if visible.contains(i) { return rows[...i].last { $0.isCurrent || $0.kind == .gap }?.line }
        }
        return visible.first { rows[$0].isCurrent }.map { rows[$0].line }
    }

    func collapse() {
        guard !isLoading, let line = foldingLine, let part = sheet.document.folding?.around(line, except: closed) else { notify("Click inside a function first"); return }
        set(closed.union([part.fold]), keep: part.fold.line)
    }
    func expand() {
        // On its first line, or on the row in place of its lines.
        guard !isLoading, let line = foldingLine, let folding = sheet.document.folding,
              let part = folding.parts.filter({ closed.contains($0.fold) && $0.fold.line <= line && line <= $0.lines.upperBound + 1 }).first else { notify("Nothing is collapsed here"); return }
        set(closed.subtracting([part.fold]), keep: part.fold.line)
    }
    func collapseAll() {
        guard !isLoading, let all = sheet.document.folding?.all, !all.isEmpty else { notify("Nothing to collapse in this file"); return }
        set(closed.union(all), keep: foldingLine.flatMap { l in sheet.document.folding?.parts.first { all.contains($0.fold) && $0.fold.line <= l && l <= $0.lines.upperBound + 1 }?.fold.line ?? l })
    }
    func expandAll() {
        guard !isLoading else { return }
        set([], keep: foldingLine)
    }
    public func toggle(_ fold: Fold) {
        guard !isLoading else { return }
        set(closed.symmetricDifference([fold]), keep: fold.line)
    }

    /// - Parameter line: Stays where it is on screen, or comes into view.
    private func set(_ new: Set<Fold>, keep line: Int32?) {
        guard let current else { return }
        view?.endFinding() // It must not miss lines that go away now.
        folds[current] = new
        let top = screen.top
        if let line, let row = sheet.row(ofLine: line), top >= 0 { nextAnchor = (line, max(0, Double(sheet.line(ofRow: row)) - top)) }
        reload()
    }

    /// Shows the lines that a row stands for.
    public func showGap(_ row: Int) {
        let rows = sheet.rows
        guard !isLoading, rows.indices.contains(row), rows[row].kind == .gap else { return }
        let i = rows[..<row].filter { $0.kind == .gap }.count
        guard sheet.document.gaps.indices.contains(i) else { return }
        let lines = sheet.document.gaps[i]
        if options.onlyChanges { shownParts.append(lines) }
        if let current, let closed = folds[current] {
            let inside = Set((sheet.document.folding?.parts ?? []).filter { $0.lines.overlaps(lines) }.map(\.fold))
            // From the outside in: what is collapsed inside stays so.
            if let outer = closed.intersection(inside).min(by: { $0.line < $1.line }) { folds[current]!.remove(outer) }
        }
        // The lines appear where the row was, not above the screen.
        nextAnchor = (lines.lowerBound, Double(sheet.line(ofRow: row)) - screen.top)
        reload()
    }
}
