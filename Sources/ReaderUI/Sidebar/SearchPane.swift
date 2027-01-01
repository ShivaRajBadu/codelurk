import AppKit
import ReaderCore

/// Search across all files: a field, a one-line summary, and matches grouped by file.
final class SearchPane: NSView, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let desk: Desk
    let found: FolderSearch
    let field = NSSearchField()
    let table = NSTableView()
    let summary = NSTextField(wrappingLabelWithString: "")

    init(_ desk: Desk) {
        self.desk = desk
        found = desk.search
        super.init(frame: .zero)
        found.onChange = { [weak self] in self?.update(isMore: $0) }
        field.placeholderString = "Search in all files"
        field.toolTip = "Ignores case unless you type a capital letter"
        field.sendsSearchStringImmediately = true
        field.delegate = self
        field.setAccessibilityLabel("Search in all files")
        summary.font = .systemFont(ofSize: 11)
        summary.textColor = .secondaryLabelColor
        summary.isSelectable = false
        let column = NSTableColumn(identifier: .init("main"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .inset
        table.backgroundColor = .clear
        table.rowHeight = 21
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel("Search results")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        for v in [field, summary, scroll] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: topAnchor), field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            summary.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 7), summary.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12), summary.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 5), scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func focus(with text: String?) {
        if let text { found.search(text) }
        window?.makeFirstResponder(field)
        field.selectText(nil)
    }
    func search() { if field.stringValue == found.typed { found.search() } else { found.search(field.stringValue) } }

    private func update(isMore: Bool) {
        if field.stringValue != found.typed { field.stringValue = found.typed }
        summary.stringValue = found.summary
        let selected = isMore ? table.selectedRow : -1
        opening = false
        table.reloadData()
        if selected >= 0 { table.selectRowIndexes([selected], byExtendingSelection: false) }
        opening = true
    }
    private var opening = true

    // MARK: Keyboard

    func controlTextDidChange(_ n: Notification) { found.type(field.stringValue) }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): search()
        case #selector(NSResponder.moveDown(_:)):
            guard found.items.count > 1 else { return true }
            window?.makeFirstResponder(table)
            if table.selectedRow < 0 { table.selectRowIndexes([1], byExtendingSelection: false) }
        default: return false
        }
        return true
    }

    // MARK: Results

    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { PanelRow() }
    func numberOfRows(in t: NSTableView) -> Int { found.items.count }
    func tableView(_ t: NSTableView, shouldSelectRow row: Int) -> Bool { if case .match = found.items[row] { return true }; return false }

    func tableViewSelectionDidChange(_ n: Notification) {
        // With the mouse, `clicked` opens it, also when it was selected already.
        if opening, !(table.window?.currentEvent.map { [.leftMouseDown, .leftMouseUp, .leftMouseDragged].contains($0.type) && $0.window === table.window } ?? false) { open(row: table.selectedRow) }
    }
    @objc private func clicked() { open(row: table.clickedRow) }
    func open(row: Int) { if found.items.indices.contains(row), case .match(let m) = found.items[row] { desk.openOnDisk(m.path, line: m.line, text: found.words) } }

    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = LabelCell.reuse(in: t)
        let s = NSMutableAttributedString()
        func add(_ text: String, _ font: NSFont, _ color: NSColor) { s.append(NSAttributedString(string: text.visible, attributes: [.font: font, .foregroundColor: color])) }
        switch found.items[row] {
        case .file(let path, let count):
            let folder = path.parentFolder
            s.append(FileIcon.inText(FileIcon.file(path)))
            add("  " + path.lastPart, .systemFont(ofSize: 12, weight: .semibold), .labelColor)
            add("  \(count)" + (folder.isEmpty ? "" : "  \(folder)"), .systemFont(ofSize: 11), .secondaryLabelColor)
            cell.toolTip = path.visible
        case .match(let m):
            let mono = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            add("  \(m.line + 1)  ", mono, .secondaryLabelColor)
            let offset = s.length
            add(m.preview.replacingOccurrences(of: "\t", with: " "), mono, .labelColor)
            let r = NSRange(location: offset + m.highlight.lowerBound, length: m.highlight.count)
            if NSMaxRange(r) <= s.length { s.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold), .foregroundColor: Theme.modified], range: r) }
            cell.toolTip = m.preview.visible
        }
        cell.textField?.setSingleLine(s, truncating: .byTruncatingTail)
        return cell
    }
}
