import AppKit
import ReaderCore

/// Search across all files: a field, a one-line summary, and matches grouped by file.
final class SearchPane: NSView, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private enum Item { case file(String, Int), match(SearchMatch) }

    /// Supplies the folder and its files when a search starts.
    var provider: ((@escaping (_ root: String, _ files: [String], _ partial: Bool) -> Void) -> Void)?
    var onOpen: ((SearchMatch, String) -> Void)?
    let field = NSSearchField()
    let table = NSTableView()
    let summary = NSTextField(wrappingLabelWithString: "")
    private(set) var matches: [SearchMatch] = []
    private(set) var isSearching = false
    private var items: [Item] = []
    private var job: FileSearch?
    private var request = 0
    private var query = ""
    private var wholeWord = false

    override init(frame: NSRect) {
        super.init(frame: frame)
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
        if let text { wholeWord = false; field.stringValue = text; search() }
        window?.makeFirstResponder(field)
        field.selectText(nil)
    }

    /// Lists every place a name is used.
    func findUses(of name: String) {
        field.stringValue = name
        wholeWord = true
        search()
    }

    /// Shows results found elsewhere, such as several definitions of one name.
    func present(_ found: [SearchMatch], name: String) {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(searchNow), object: nil)
        job?.cancel()
        job = nil
        request += 1
        isSearching = false
        query = name
        field.stringValue = name
        show(found, summary: "\(found.count) definitions of “\(name.visible)”.")
    }

    func reset() {
        wholeWord = false
        field.stringValue = ""
        search()
    }

    func search() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(searchNow), object: nil)
        searchNow()
    }

    @objc private func searchNow() {
        job?.cancel()
        job = nil
        request += 1
        let id = request
        query = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard query.utf8.count >= 2 else {
            isSearching = false
            show([], summary: query.isEmpty ? "" : "Type at least 2 characters.")
            return
        }
        isSearching = true
        summary.stringValue = "Searching…"
        provider? { [weak self] root, files, partial in
            guard let self, id == self.request else { return }
            let job = FileSearch(), query = self.query
            self.job = job
            job.start(root: root, files: files, query: query, wholeWord: self.wholeWord) { [weak self] found, done in
                guard let self, id == self.request else { return }
                self.isSearching = !done
                self.show(found, summary: Self.describe(found, done: done, partial: partial))
            }
        }
    }

    private static func describe(_ found: [SearchMatch], done: Bool, partial: Bool) -> String {
        let files = Set(found.map(\.path)).count
        let scope = partial ? " This folder is very large, so only the first \(Workspace.maxFiles.formatted()) files are searched." : ""
        if found.isEmpty { return done ? "No matches." + scope : "Searching…" }
        let capped = found.count >= FileSearch.maxMatches ? "First " : ""
        return "\(capped)\(found.count.formatted()) \(found.count == 1 ? "line" : "lines") in \(files.formatted()) \(files == 1 ? "file" : "files")" + (done ? "." : "…") + scope
    }

    private func show(_ found: [SearchMatch], summary text: String) {
        summary.stringValue = text
        // Results only ever grow while searching, so the selected row stays where it is.
        let selected = found.count >= matches.count && found.first == matches.first ? table.selectedRow : -1
        matches = found
        items = []
        var i = 0
        while i < found.count {
            var j = i
            while j < found.count, found[j].path == found[i].path { j += 1 }
            items.append(.file(found[i].path, j - i))
            items += found[i..<j].map(Item.match)
            i = j
        }
        opening = false
        table.reloadData()
        if selected >= 0 { table.selectRowIndexes([selected], byExtendingSelection: false) }
        opening = true
    }
    private var opening = true

    // MARK: Keyboard

    func controlTextDidChange(_ n: Notification) {
        wholeWord = false
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(searchNow), object: nil)
        perform(#selector(searchNow), with: nil, afterDelay: 0.2)
    }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): search()
        case #selector(NSResponder.moveDown(_:)):
            guard items.count > 1 else { return true }
            window?.makeFirstResponder(table)
            if table.selectedRow < 0 { table.selectRowIndexes([1], byExtendingSelection: false) }
        default: return false
        }
        return true
    }

    // MARK: Results

    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { PanelRow() }
    func numberOfRows(in t: NSTableView) -> Int { items.count }
    func tableView(_ t: NSTableView, shouldSelectRow row: Int) -> Bool { if case .match = items[row] { return true }; return false }

    func tableViewSelectionDidChange(_ n: Notification) {
        // With the mouse, `clicked` opens it, also when it was selected already.
        if opening, !(table.window?.currentEvent.map { [.leftMouseDown, .leftMouseUp, .leftMouseDragged].contains($0.type) && $0.window === table.window } ?? false) { open(row: table.selectedRow) }
    }
    @objc private func clicked() { open(row: table.clickedRow) }
    func open(row: Int) { if items.indices.contains(row), case .match(let m) = items[row] { onOpen?(m, query) } }

    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = LabelCell.reuse(in: t)
        let s = NSMutableAttributedString()
        func add(_ text: String, _ font: NSFont, _ color: NSColor) { s.append(NSAttributedString(string: text.visible, attributes: [.font: font, .foregroundColor: color])) }
        switch items[row] {
        case .file(let path, let count):
            let p = path as NSString, folder = p.deletingLastPathComponent
            s.append(FileIcon.inText(FileIcon.file(path)))
            add("  " + p.lastPathComponent, .systemFont(ofSize: 12, weight: .semibold), .labelColor)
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
