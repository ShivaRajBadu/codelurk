import AppKit
import ReaderCore

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}

final class QuickOpen: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    let field = NSTextField()
    let table = NSTableView()
    private(set) var results: [String] = []
    private var index = FuzzyIndex([])
    private let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 380), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
    private let onOpen: (String) -> Void
    var onLine: ((Int32) -> Void)?
    private(set) var mode = Mode.files
    private var symbolRows: [Symbol] = []
    var isVisible: Bool { panel.isVisible }

    init(onOpen: @escaping (String) -> Void) {
        self.onOpen = onOpen
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        field.placeholderString = "Find a file by name"
        field.font = .systemFont(ofSize: 18)
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        table.addTableColumn(NSTableColumn(identifier: .init("main")))
        table.headerView = nil
        table.rowHeight = 26
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(openSelected)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let content = panel.contentView!
        for v in [field, scroll] { v.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(v) }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: content.topAnchor, constant: 14), field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16), field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 12), scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor), scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    func show(over window: NSWindow, mode: Mode = .files) {
        field.stringValue = ""
        self.mode = mode
        switch mode {
        case .files: setFiles([])
        case .symbols(let s):
            field.placeholderString = s.isEmpty ? "No symbols found in this file" : "Go to a symbol in this file"
            index = FuzzyIndex(s.map(\.name))
            search()
        case .line:
            field.placeholderString = "Go to line number"
            index = FuzzyIndex([])
            search()
        }
        let f = window.frame
        panel.setFrameOrigin(NSPoint(x: f.midX - 300, y: f.maxY - 480))
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    func setFiles(_ files: [String], partial: Bool = false) {
        guard case .files = mode else { return } // The list arrived after the box moved on.
        field.placeholderString = partial ? "Find a file by name (first \(Workspace.maxFiles.formatted()) files)" : "Find a file by name"
        index = FuzzyIndex(files)
        search()
    }
    func close() { panel.close() }
    func windowDidResignKey(_ n: Notification) { panel.close() }
    func windowWillClose(_ n: Notification) { index = FuzzyIndex([]); results = []; symbolRows = []; mode = .files; table.reloadData() }

    func search() {
        if case .symbols(let all) = mode {
            symbolRows = index.indices(field.stringValue, limit: 2000).map { all[$0] }
            results = symbolRows.map(\.name)
        } else { results = index.search(field.stringValue) }
        table.reloadData()
        if !results.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false); table.scrollRowToVisible(0) }
    }

    func controlTextDidChange(_ n: Notification) { search() }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.moveDown(_:)): move(1)
        case #selector(NSResponder.moveUp(_:)): move(-1)
        case #selector(NSResponder.insertNewline(_:)): openSelected()
        case #selector(NSResponder.cancelOperation(_:)): panel.close()
        default: return false
        }
        return true
    }

    private func move(_ by: Int) {
        guard !results.isEmpty else { return }
        let i = min(max(table.selectedRow + by, 0), results.count - 1)
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    @objc func openSelected() {
        if case .line = mode {
            guard let n = Int32(field.stringValue.trimmingCharacters(in: .whitespaces)), n > 0 else { NSSound.beep(); return }
            panel.close()
            onLine?(n - 1)
            return
        }
        guard results.indices.contains(table.selectedRow) else { return }
        let path = results[table.selectedRow]
        if case .symbols = mode {
            let line = symbolRows[table.selectedRow].line
            panel.close()
            onLine?(line)
            return
        }
        panel.close()
        onOpen(path)
    }

    func numberOfRows(in t: NSTableView) -> Int { results.count }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = LabelCell.reuse(in: t)
        if case .symbols = mode {
            let sym = symbolRows[row]
            // Indent by nesting while browsing; a filtered list is in match order, where it means nothing.
            let pad = field.stringValue.isEmpty ? String(repeating: " ", count: min(sym.indent, 12)) : ""
            let s = NSMutableAttributedString(string: pad + sym.name, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.labelColor])
            s.append(NSAttributedString(string: "   \(sym.kind)  \(sym.line + 1)", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]))
            cell.textField?.setSingleLine(s, truncating: .byTruncatingTail)
            cell.toolTip = nil
            return cell
        }
        let path = results[row] as NSString, folder = path.deletingLastPathComponent
        let s = NSMutableAttributedString(string: path.lastPathComponent, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.labelColor])
        if !folder.isEmpty { s.append(NSAttributedString(string: "   " + folder, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])) }
        cell.textField?.setSingleLine(s, truncating: .byTruncatingMiddle)
        cell.toolTip = path as String
        return cell
    }
}
