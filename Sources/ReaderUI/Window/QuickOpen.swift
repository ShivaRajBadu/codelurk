import AppKit
import ReaderCore

/// What the quick-open box offers: files, symbols, commits, commands, or a value to type.
struct QuickList {
    struct Row {
        var title: String
        /// Quieter text after the title.
        var detail = ""
        /// The detail is always in view, at the end of the row, and a long title is cut instead.
        var detailAtEnd = false
        var tip: String?
        var icon: NSImage?
    }
    /// Shown while the box is empty. Says what can be found here.
    var placeholder: String
    /// What typing looks through, one name for each choice.
    var names: [String] = []
    /// Typing finds whole pieces of text, and the list keeps its order. For lists that are sorted by date.
    var keepsOrder = false
    /// How many matches to show.
    var limit = 50
    var truncation = NSLineBreakMode.byTruncatingTail
    /// How a choice looks. The second value is true once something was typed, when the list is in order of best match.
    var row: (_ index: Int, _ isFiltered: Bool) -> Row = { _, _ in Row(title: "") }
    var open: (_ index: Int) -> Void = { _ in }
    /// For a value that is typed and not chosen, such as a line number. Returns false if it makes no sense.
    var typed: ((String) -> Bool)?
    /// The box closed, or shows something else.
    var onClose: () -> Void = {}
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}

/// A box for finding something by typing a few of its letters.
final class QuickOpen: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    let field = NSTextField()
    let table = NSTableView()
    private let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 380), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
    private var list = QuickList(placeholder: "")
    private var index = FuzzyIndex([])
    /// The choices on screen, as positions in the list.
    private var shown: [Int] = []
    private var visit = 0
    var isVisible: Bool { panel.isVisible }
    var results: [String] { shown.map { list.names[$0] } }

    override init() {
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        field.font = .systemFont(ofSize: 18)
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        table.addTableColumn(NSTableColumn(identifier: .init("main")))
        table.headerView = nil
        table.rowHeight = 28
        table.style = .inset
        table.backgroundColor = .clear
        table.intercellSpacing.height = 0
        panel.backgroundColor = Theme.panel
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(openSelected)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let content = panel.contentView!
        for v in [field, scroll] { v.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(v) }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: content.topAnchor, constant: 14), field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16), field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 12), scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor), scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    /// Opens the box. A list that takes time to make can follow later, through `update` with the number this returns.
    @discardableResult
    func show(_ list: QuickList, over window: NSWindow) -> Int {
        visit += 1
        self.list.onClose()
        field.stringValue = ""
        fill(list)
        let f = window.frame
        panel.setFrameOrigin(NSPoint(x: f.midX - 300, y: f.maxY - 480))
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        return visit
    }
    /// Ignored if the box was closed or shows something else by now.
    func update(_ visit: Int, _ list: QuickList) { if visit == self.visit, isVisible { fill(list) } }

    private func fill(_ list: QuickList) {
        self.list = list
        field.placeholderString = list.placeholder
        index = FuzzyIndex(list.names)
        search()
    }

    func close() { panel.close() }
    func windowDidResignKey(_ n: Notification) { panel.close() }
    func windowWillClose(_ n: Notification) {
        visit += 1
        list.onClose()
        list = QuickList(placeholder: "")
        index = FuzzyIndex([])
        shown = []
        table.reloadData()
    }

    func search() {
        if list.keepsOrder {
            let words = field.stringValue.lowercased().split(separator: " ")
            shown = Array(list.names.indices.lazy.filter { [list] i in words.allSatisfy(list.names[i].lowercased().contains) }.prefix(list.limit))
        } else { shown = index.indices(field.stringValue, limit: list.limit) }
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false); table.scrollRowToVisible(0) }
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
        guard !shown.isEmpty else { return }
        let i = min(max(table.selectedRow + by, 0), shown.count - 1)
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    @objc func openSelected() {
        if let typed = list.typed {
            if typed(field.stringValue.trimmingCharacters(in: .whitespaces)) { panel.close() } else { NSSound.beep() }
            return
        }
        guard shown.indices.contains(table.selectedRow) else { return }
        let choice = shown[table.selectedRow], open = list.open
        panel.close()
        open(choice)
    }

    func numberOfRows(in t: NSTableView) -> Int { shown.count }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { PanelRow() }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = LabelCell.reuse(in: t), r = list.row(shown[row], !field.stringValue.isEmpty)
        let s = NSMutableAttributedString()
        if let icon = r.icon { s.append(FileIcon.inText(icon, size: 15)); s.append(NSAttributedString(string: "   ")) }
        s.append(NSAttributedString(string: r.title.visible, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.labelColor]))
        if !r.detail.isEmpty, !r.detailAtEnd { s.append(NSAttributedString(string: "   " + r.detail.visible, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])) }
        cell.textField?.setSingleLine(s, truncating: list.truncation)
        cell.end.stringValue = r.detailAtEnd ? r.detail.visible : ""
        cell.toolTip = r.tip?.visible
        return cell
    }
}
