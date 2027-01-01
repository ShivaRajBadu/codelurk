import AppKit
import ReaderCore

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}

/// A box for finding something by typing a few of its letters.
final class QuickOpen: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    let field = NSTextField()
    let table = NSTableView()
    private let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 380), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
    private let quick: QuickSearch
    var isVisible: Bool { panel.isVisible }
    /// What can be chosen, by name.
    var results: [String] { quick.shown.map { quick.list.names[$0] } }

    init(_ quick: QuickSearch) {
        self.quick = quick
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

    /// The box opens, has other things in it, or closes.
    func update(over window: NSWindow, isNew: Bool) {
        if !quick.isOpen { panel.close(); return }
        if isNew { field.stringValue = "" }
        field.placeholderString = quick.list.placeholder
        showChoices()
        if !isNew { return }
        let f = window.frame
        panel.setFrameOrigin(NSPoint(x: f.midX - 300, y: f.maxY - 480))
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }
    private func showChoices() {
        table.reloadData()
        if !quick.shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false); table.scrollRowToVisible(0) }
    }

    func close() { panel.close() }
    func windowDidResignKey(_ n: Notification) { panel.close() }
    func windowWillClose(_ n: Notification) {
        quick.close()
        table.reloadData()
    }

    func search() {
        quick.find(field.stringValue)
        showChoices()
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
        guard !quick.shown.isEmpty else { return }
        let i = min(max(table.selectedRow + by, 0), quick.shown.count - 1)
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    @objc func openSelected() { if !quick.choose(table.selectedRow, typed: field.stringValue) { NSSound.beep() } }

    func numberOfRows(in t: NSTableView) -> Int { quick.shown.count }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { PanelRow() }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = LabelCell.reuse(in: t), r = quick.row(row)
        let s = NSMutableAttributedString()
        if let file = r.file { s.append(FileIcon.inText(FileIcon.file(file), size: 15)); s.append(NSAttributedString(string: "   ")) }
        s.append(NSAttributedString(string: r.title.visible, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.labelColor]))
        if !r.detail.isEmpty, !r.detailAtEnd { s.append(NSAttributedString(string: "   " + r.detail.visible, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])) }
        cell.textField?.setSingleLine(s, truncating: quick.list.cutsMiddle ? .byTruncatingMiddle : .byTruncatingTail)
        cell.end.stringValue = r.detailAtEnd ? r.detail.visible : ""
        cell.toolTip = r.tip?.visible
        return cell
    }
}
