import AppKit
import ReaderCore

extension PreviewType {
    static let table = PreviewType(["csv", "tsv"]) { input in
        input.text.map { CSVTable($0, isTSV: input.rel.lowercased().hasSuffix(".tsv")) }
    } view: { _ in TablePreview() } show: { view, table, _ in view.show(table) }
}

/// Rows and columns, with sorting.
final class TablePreview: NSView, PreviewView, NSTableViewDataSource, NSTableViewDelegate {
    private final class CopyingTable: NSTableView {
        var onCopy: (() -> Void)?
        @objc func copy(_ sender: Any?) { onCopy?() }
    }
    private let view = CopyingTable()
    var table: NSTableView { view }
    let note = NSTextField(labelWithString: "")
    private(set) var data: CSVTable?
    private var order: [Int] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        view.dataSource = self
        view.delegate = self
        view.style = .plain
        view.usesAlternatingRowBackgroundColors = true
        view.gridStyleMask = [.solidVerticalGridLineMask]
        view.columnAutoresizingStyle = .noColumnAutoresizing
        view.allowsMultipleSelection = true
        view.rowHeight = 22
        view.onCopy = { [weak self] in self?.copyRows() }
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        for v in [scroll, note] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: note.topAnchor, constant: -5), note.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), note.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirty: NSRect) { Theme.background.setFill(); bounds.fill() }

    func show(_ t: CSVTable) {
        data = t
        order = Array(t.rows.indices.dropFirst())
        let header = t.rows.first ?? []
        if view.tableColumns.map(\.title) != (0..<t.columnCount).map({ $0 < header.count ? header[$0] : "" }) {
            view.tableColumns.forEach(view.removeTableColumn)
            for c in 0..<t.columnCount {
                let column = NSTableColumn(identifier: .init("\(c)"))
                column.title = c < header.count ? header[c] : ""
                let longest = t.rows.prefix(100).map { c < $0.count ? min($0[c].count, 40) : 0 }.max() ?? 0
                column.width = max(60, CGFloat(longest) * 7.5 + 20)
                column.sortDescriptorPrototype = NSSortDescriptor(key: "\(c)", ascending: true)
                view.addTableColumn(column)
            }
        }
        sort()
        let n = max(0, t.rows.count - 1)
        note.stringValue = "\(n.formatted()) \(n == 1 ? "row" : "rows"), \(t.columnCount) \(t.columnCount == 1 ? "column" : "columns")" + (t.isPartial ? ". Only the first part of this file is shown." : "")
    }

    private func sort() {
        guard let data else { return }
        order = Array(data.rows.indices.dropFirst())
        if let d = view.sortDescriptors.first, let key = d.key, let c = Int(key), c < data.columnCount {
            let cells = data.rows.map { c < $0.count ? $0[c] : "" }, numbers = cells.map { Double($0).flatMap { $0.isNaN ? nil : $0 } } // “NaN” is a word here: it is neither more nor less than any number.
            order.sort { a, b in
                let up: Bool
                if let x = numbers[a], let y = numbers[b] { if x == y { return a < b }; up = x < y }
                else if cells[a] == cells[b] { return a < b }
                else if (numbers[a] == nil) != (numbers[b] == nil) { up = numbers[a] != nil } // Numbers before words
                else { let o = cells[a].localizedStandardCompare(cells[b]); if o == .orderedSame { return a < b }; up = o == .orderedAscending }
                return d.ascending ? up : !up
            }
        }
        view.reloadData()
    }

    func cell(_ row: Int, _ column: Int) -> String {
        guard let r = data?.rows[order[row]], column < r.count else { return "" }
        return r[column]
    }

    /// Replaced in tests, so they leave the real clipboard alone.
    var board = NSPasteboard.general
    func copyRows() {
        let text = view.selectedRowIndexes.compactMap { order.indices.contains($0) ? data?.rows[order[$0]].joined(separator: "\t") : nil }.joined(separator: "\n")
        guard !text.isEmpty else { return }
        board.clearContents()
        board.setString(text, forType: .string)
    }

    func numberOfRows(in t: NSTableView) -> Int { order.count }
    func tableView(_ t: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) { sort() }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let id = column?.identifier.rawValue, let c = Int(id) else { return nil }
        let v = LabelCell.reuse(in: t), text = cell(row, c)
        v.textField?.lineBreakMode = .byTruncatingTail
        v.textField?.maximumNumberOfLines = 1
        v.textField?.stringValue = text.replacingOccurrences(of: "\n", with: " ")
        v.toolTip = text.count > 30 ? text : nil
        return v
    }
}
