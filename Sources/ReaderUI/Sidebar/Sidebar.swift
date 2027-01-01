import AppKit
import ReaderCore

final class Node: NSObject {
    let name: String
    let rel: String
    let isDirectory: Bool
    var children: [Node]?

    init(name: String, rel: String, isDirectory: Bool) { self.name = name; self.rel = rel; self.isDirectory = isDirectory }

    /// Reads the folder, reusing nodes that still exist so expanded folders stay open. Returns whether anything changed.
    @discardableResult
    func reload(root: String) -> Bool {
        // Disks from other systems can hold two names that are the same here.
        let old = Dictionary((children ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let entries = Workspace.list(rel.isEmpty ? root : root + "/" + rel).filter { $0.name != ".git" && $0.name != ".DS_Store" }
        if let children, entries.count == children.count, entries.allSatisfy({ old[$0.name]?.isDirectory == $0.isDirectory }) { return false }
        children = entries.map { e in
            if let n = old[e.name], n.isDirectory == e.isDirectory { return n }
            return Node(name: e.name, rel: rel.isEmpty ? e.name : rel + "/" + e.name, isDirectory: e.isDirectory)
        }.sorted { $0.isDirectory != $1.isDirectory ? $0.isDirectory : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return true
    }
}

private final class RowCell: NSTableCellView {
    let badge = NSTextField(labelWithString: "")
    init(id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        let icon = NSImageView(), label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        badge.font = .monospacedSystemFont(ofSize: 10, weight: .bold)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        for v in [icon, label, badge] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        imageView = icon
        textField = label
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2), icon.centerYAnchor.constraint(equalTo: centerYAnchor), icon.widthAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 5), label.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 6),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6), badge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class Sidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onOpen: ((String) -> Void)?
    /// Double-clicking a file keeps its tab.
    var onKeep: ((String) -> Void)?
    let outline = NSOutlineView()
    let table = NSTableView()
    let search = SearchPane()
    let compare = FlatPopUp()
    /// A quiet remark about the list below it.
    let remark = NSTextField(wrappingLabelWithString: "")
    /// Takes the position of the choice.
    var onCompare: ((Int) -> Void)?
    /// The list on screen: files, changes or search.
    private(set) var tab = 0
    /// The list or the number of changes is another one.
    var onTab: (() -> Void)?
    let heading = NSTextField(labelWithString: "")
    private let outlineScroll = NSScrollView(), tableScroll = NSScrollView()
    let empty = NSTextField(wrappingLabelWithString: "")
    private(set) var rootNode: Node?
    private var rootPath = ""
    private(set) var changes: [String: Change] = [:]
    /// Newest first, and then the files that nobody reads.
    private(set) var ordered: [String] = []
    /// Rows before the group of generated files, and whether that is open.
    private var plainCount = 0, showsGenerated = false
    /// A changed file came into view, and its lines haven't been counted.
    var onCount: ((String) -> Void)?
    private(set) var counts: [String: LineCount] = [:]
    private var changedFolders: Set<String> = []
    private var updating = false

    override func loadView() {
        let v = PanelView()
        v.frame = NSRect(x: 0, y: 0, width: 270, height: 600)
        for t in [outline, table] {
            let column = NSTableColumn(identifier: .init("main"))
            column.resizingMask = .autoresizingMask
            t.addTableColumn(column)
            t.headerView = nil
            t.style = .inset // The usual one for sidebars dims all pictures.
            t.rowHeight = 23
            t.intercellSpacing.height = 0
            t.backgroundColor = .clear
            t.target = self
            t.doubleAction = #selector(doubleClicked)
        }
        outline.outlineTableColumn = outline.tableColumns[0]
        outline.indentationPerLevel = 13
        outline.autoresizesOutlineColumn = false
        outline.dataSource = self
        outline.delegate = self
        outline.action = #selector(outlineClicked)
        outline.setAccessibilityLabel("Files")
        table.action = #selector(tableClicked)
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Changed files")
        for (s, d) in [(outlineScroll, outline as NSView), (tableScroll, table)] {
            s.documentView = d
            s.drawsBackground = false
            s.hasVerticalScroller = true
            s.autohidesScrollers = true
        }
        heading.font = .systemFont(ofSize: 12, weight: .medium)
        heading.textColor = Theme.panelText
        heading.lineBreakMode = .byTruncatingMiddle
        heading.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        compare.controlSize = .small
        compare.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        compare.target = self
        compare.action = #selector(compareChanged)
        compare.setAccessibilityLabel("Show changes")
        compare.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        remark.font = .systemFont(ofSize: 11)
        remark.textColor = .secondaryLabelColor
        remark.isSelectable = false
        remark.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let above = NSStackView(views: [compare, remark])
        above.orientation = .vertical
        above.alignment = .leading
        above.spacing = 6
        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        empty.isSelectable = false
        for s in [heading, outlineScroll, above, tableScroll, search, empty] as [NSView] { s.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(s) }
        var c = [
            heading.topAnchor.constraint(equalTo: v.topAnchor, constant: 10), heading.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 14), heading.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -10),
            empty.centerYAnchor.constraint(equalTo: v.centerYAnchor), empty.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 20), empty.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -20),
        ]
        c += [above.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8), above.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 10), above.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -10), compare.widthAnchor.constraint(equalTo: above.widthAnchor), remark.widthAnchor.constraint(equalTo: above.widthAnchor)]
        for s in [outlineScroll, tableScroll, search] as [NSView] {
            c += [s.topAnchor.constraint(equalTo: s === tableScroll ? above.bottomAnchor : heading.bottomAnchor, constant: 2), s.leadingAnchor.constraint(equalTo: v.leadingAnchor), s.trailingAnchor.constraint(equalTo: v.trailingAnchor), s.bottomAnchor.constraint(equalTo: v.bottomAnchor)]
        }
        NSLayoutConstraint.activate(c)
        view = v
        showTab(0)
    }

    @objc private func compareChanged() { onCompare?(compare.indexOfSelectedItem) }

    /// What the list can be compared with, which of those is chosen, what an empty list says, and a remark.
    func setCompare(_ titles: [String], selected: Int, empty text: String, remark note: String) {
        let titles = titles.map(\.visible)
        if compare.itemTitles != titles {
            compare.removeAllItems()
            // Not `addItems`, which drops a title that is there already.
            for t in titles { compare.menu?.addItem(withTitle: t, action: nil, keyEquivalent: "") }
        }
        compare.selectItem(at: selected)
        emptyText = text.visible
        remark.stringValue = note.visible
        tabChanged()
    }

    /// What an empty list of changes says, if there is a folder.
    private var emptyText = ""
    private func updateEmpty() {
        empty.stringValue = rootNode == nil ? "Open a folder, or drop one here." : emptyText
        empty.isHidden = rootNode != nil && (tab != 1 || !ordered.isEmpty) || rootNode == nil && tab == 2
    }

    func showTab(_ i: Int) {
        tab = i
        tabChanged()
    }

    private func tabChanged() {
        heading.stringValue = tab == 0 ? rootNode.map(\.name.visible) ?? "Files" : tab == 1 ? "Changes" : "Search"
        outlineScroll.isHidden = tab != 0
        tableScroll.isHidden = tab != 1
        compare.isHidden = tab != 1
        remark.isHidden = tab != 1 || remark.stringValue.isEmpty
        search.isHidden = tab != 2
        updateEmpty()
        onTab?()
    }

    func setRoot(_ path: String) {
        rootPath = path
        openFile = nil
        showsGenerated = false
        let n = Node(name: (path as NSString).lastPathComponent, rel: "", isDirectory: true)
        n.reload(root: path)
        rootNode = n
        tabChanged()
        updating = true
        outline.reloadData()
        updating = false
        update(changes: [:], folders: [])
    }

    func update(changes new: [String: Change], folders: Set<String>) {
        changes = new
        ordered = new.keys.sorted { new[$0]!.date != new[$1]!.date ? new[$0]!.date > new[$1]!.date : $0 < $1 }
        let generated = new.isEmpty ? GeneratedFiles() : GeneratedFiles(root: rootPath)
        let last = ordered.filter(generated.contains)
        if !last.isEmpty { let some = Set(last); ordered = ordered.filter { !some.contains($0) } + last }
        plainCount = ordered.count - last.count
        counts = counts.filter { new[$0.key] != nil }
        changedFolders = []
        for path in new.keys {
            var p = (path as NSString).deletingLastPathComponent
            while !p.isEmpty, changedFolders.insert(p).inserted { p = (p as NSString).deletingLastPathComponent }
        }
        updating = true
        for f in folders { if let n = loadedNode(f), n.children != nil, n.reload(root: rootPath) { outline.reloadItem(n === rootNode ? nil : n, reloadChildren: true) } }
        // Reloading a folder drops its selection. Restore it, unless the file is in a folder the user closed.
        if let openFile, let n = loadedNode(openFile), n !== rootNode {
            let row = outline.row(forItem: n)
            if row >= 0, outline.selectedRow != row { outline.selectRowIndexes([row], byExtendingSelection: false) }
        }
        let visible = outline.rows(in: outline.visibleRect)
        if visible.length > 0 { outline.reloadData(forRowIndexes: IndexSet(integersIn: visible.location..<NSMaxRange(visible)), columnIndexes: [0]) }
        table.reloadData()
        selectInTable()
        updating = false
        onTab?()
        updateEmpty()
    }

    private var openFile: String?

    private func loadedNode(_ rel: String) -> Node? {
        var n = rootNode
        for part in rel.split(separator: "/") { n = n?.children?.first { $0.name == part } }
        return n
    }

    /// Selects the open file in both lists without opening it again. Nil means no file is open.
    func reveal(_ rel: String?) {
        guard let rootNode else { return }
        updating = true
        defer { updating = false }
        guard let rel else {
            openFile = nil
            outline.deselectAll(nil)
            table.deselectAll(nil)
            return
        }
        var n = rootNode
        for part in rel.split(separator: "/") {
            if n.children == nil { n.reload(root: rootPath) }
            if n !== rootNode { outline.expandItem(n) }
            guard let next = n.children?.first(where: { $0.name == part }) else { outline.deselectAll(nil); n = rootNode; break }
            n = next
        }
        let row = n === rootNode ? -1 : outline.row(forItem: n)
        if row >= 0 { outline.selectRowIndexes([row], byExtendingSelection: false); outline.scrollRowToVisible(row) }
        openFile = rel
        if let i = ordered.firstIndex(of: rel), i >= plainCount, !isGroupOpen { showsGenerated = true; table.reloadData() }
        selectInTable()
        if table.selectedRow >= 0 { table.scrollRowToVisible(table.selectedRow) }
    }

    // MARK: File tree

    func outlineView(_ o: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let n = item as? Node ?? rootNode else { return 0 }
        if n.children == nil { n.reload(root: rootPath) }
        return n.children?.count ?? 0
    }
    func outlineView(_ o: NSOutlineView, child i: Int, ofItem item: Any?) -> Any { (item as? Node ?? rootNode!).children![i] }
    func outlineView(_ o: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as! Node).isDirectory }

    func outlineViewItemWillExpand(_ n: Notification) {
        // Folders we don't watch (node_modules) may be stale by the time they are opened again.
        (n.userInfo?["NSObject"] as? Node)?.reload(root: rootPath)
    }

    func outlineView(_ o: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        let n = item as! Node
        let c = cell(o)
        c.imageView?.image = n.isDirectory ? FileIcon.folder(n.name, isOpen: o.isItemExpanded(n)) : FileIcon.file(n.name)
        c.textField?.stringValue = n.name.visible
        c.toolTip = n.rel.visible
        if let change = changes[n.rel] { style(c, change) }
        else if n.isDirectory, changedFolders.contains(n.rel) {
            c.textField?.textColor = Theme.modified
            c.badge.stringValue = "•"
            c.badge.textColor = Theme.modified
            c.badge.setAccessibilityLabel("Contains changes")
        } else {
            c.textField?.textColor = Workspace.skippedDirectories.contains(n.name) && n.isDirectory ? Theme.quietText : Theme.panelText
            c.badge.stringValue = ""
            c.badge.setAccessibilityLabel(nil)
        }
        return c
    }

    func outlineView(_ o: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { PanelRow() }
    func outlineView(_ o: NSOutlineView, didAdd view: NSTableRowView, forRow row: Int) { drawGuides(view, row) }
    /// A line below each open folder that a file is in, under the middle of the folder's arrow.
    private func drawGuides(_ view: NSTableRowView, _ row: Int) {
        guard let view = view as? PanelRow else { return }
        let level = outline.level(forRow: row), first = level > 0 ? outline.frameOfOutlineCell(atRow: row).midX : 0
        // Files have no arrow, so their place is worked out from the cell.
        let own = first > 0 ? first : outline.frameOfCell(atColumn: 0, row: row).minX - 9
        view.guides = level > 0 ? (1...level).map { (own - CGFloat($0) * outline.indentationPerLevel).rounded() } : []
    }
    /// The picture of a folder shows whether it is open.
    func outlineViewItemDidExpand(_ n: Notification) { showFolder(n) }
    func outlineViewItemDidCollapse(_ n: Notification) { showFolder(n) }
    private func showFolder(_ n: Notification) {
        guard let node = n.userInfo?["NSObject"] as? Node else { return }
        let row = outline.row(forItem: node)
        if row >= 0, let c = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? RowCell { c.imageView?.image = FileIcon.folder(node.name, isOpen: outline.isItemExpanded(node)) }
    }

    func outlineViewSelectionDidChange(_ n: Notification) {
        guard !updating, let node = outline.item(atRow: outline.selectedRow) as? Node, !node.isDirectory else { return }
        onOpen?(node.rel)
    }

    @objc private func outlineClicked() {
        guard let node = outline.item(atRow: outline.clickedRow) as? Node else { return }
        if !node.isDirectory { if node.rel != openFile { onOpen?(node.rel) }; return } // Selected, but not open any more.
        if outline.isItemExpanded(node) { outline.animator().collapseItem(node) } else { outline.animator().expandItem(node) }
    }

    @objc private func tableClicked() {
        if hasGroup, table.clickedRow == plainCount { toggleGenerated(); return }
        if let rel = file(atRow: table.clickedRow), rel != openFile { onOpen?(rel) }
    }

    @objc private func doubleClicked(_ t: NSTableView) {
        if t === table { if let rel = file(atRow: t.clickedRow) { onKeep?(rel) } }
        else if let node = outline.item(atRow: outline.clickedRow) as? Node, !node.isDirectory { onKeep?(node.rel) }
    }

    // MARK: Changes

    private var hasGroup: Bool { plainCount < ordered.count }
    /// With nothing else to show, the group is always open.
    private var isGroupOpen: Bool { showsGenerated || plainCount == 0 }
    /// The file in a row of the list. Nil for the title of the group.
    func file(atRow row: Int) -> String? {
        if row < 0 || row == plainCount && hasGroup { return nil }
        let i = row < plainCount ? row : row - 1
        return ordered.indices.contains(i) ? ordered[i] : nil
    }
    private func selectInTable() {
        let i = openFile.flatMap(ordered.firstIndex).map { $0 < plainCount ? $0 : isGroupOpen ? $0 + 1 : -1 } ?? -1
        if i >= 0 { table.selectRowIndexes([i], byExtendingSelection: false) } else { table.deselectAll(nil) }
    }
    func toggleGenerated() {
        showsGenerated.toggle()
        updating = true
        table.reloadData()
        selectInTable()
        updating = false
    }
    func setCount(_ c: LineCount, for rel: String) {
        guard changes[rel] != nil else { return }
        counts[rel] = c
        if let i = ordered.firstIndex(of: rel) { let row = i < plainCount ? i : i + 1; if row < table.numberOfRows { table.reloadData(forRowIndexes: [row], columnIndexes: [0]) } }
    }
    func forgetCounts() {
        counts = [:]
        let visible = table.rows(in: table.visibleRect)
        if visible.length > 0 { table.reloadData(forRowIndexes: IndexSet(integersIn: visible.location..<NSMaxRange(visible)), columnIndexes: [0]) }
    }

    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { PanelRow() }
    func numberOfRows(in t: NSTableView) -> Int { plainCount + (hasGroup ? 1 + (isGroupOpen ? ordered.count - plainCount : 0) : 0) }
    func tableView(_ t: NSTableView, shouldSelectRow row: Int) -> Bool { file(atRow: row) != nil }

    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let c = cell(t)
        guard let rel = file(atRow: row) else {
            c.imageView?.image = NSImage(systemSymbolName: isGroupOpen ? "chevron.down" : "chevron.right", accessibilityDescription: isGroupOpen ? "Open" : "Closed")
            c.textField?.stringValue = "Generated files (\((ordered.count - plainCount).formatted()))"
            c.textField?.textColor = .secondaryLabelColor
            c.badge.stringValue = ""
            c.badge.setAccessibilityLabel(nil)
            c.toolTip = "Lock files and others that a program writes"
            return c
        }
        c.imageView?.image = FileIcon.file(rel)
        let folder = (rel as NSString).deletingLastPathComponent
        c.textField?.stringValue = ((rel as NSString).lastPathComponent + (folder.isEmpty ? "" : "  \(folder)")).visible
        c.toolTip = rel.visible
        if let change = changes[rel] {
            style(c, change)
            let count = counts[rel]
            if let added = count?.added, let removed = count?.removed, added + removed > 0 {
                func short(_ n: Int) -> String { n < 1000 ? "\(n)" : n < 10_000 ? String(format: "%.1fk", Double(n / 100) / 10) : "\(n / 1000)k" }
                let s = NSMutableAttributedString()
                func add(_ text: String, _ color: NSColor, _ weight: NSFont.Weight) { s.append(NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: weight), .foregroundColor: color])) }
                if added > 0 { add("+\(short(added)) ", Theme.added, .regular) }
                if removed > 0 { add("−\(short(removed)) ", Theme.removed, .regular) }
                add(" " + c.badge.stringValue, Theme.color(change.kind), .bold)
                c.badge.attributedStringValue = s
                c.badge.setAccessibilityLabel("\(Theme.label(change)), \(added) added, \(removed) removed")
            }
            if count?.change != change { onCount?(rel) }
        }
        return c
    }

    func tableViewSelectionDidChange(_ n: Notification) {
        guard !updating, let rel = file(atRow: table.selectedRow) else { return }
        openFile = rel
        onOpen?(rel)
    }

    private func cell(_ t: NSTableView) -> RowCell {
        let id = NSUserInterfaceItemIdentifier("row")
        return t.makeView(withIdentifier: id, owner: nil) as? RowCell ?? RowCell(id: id)
    }

    private func style(_ c: RowCell, _ change: Change) {
        let kind = change.kind
        c.textField?.textColor = Theme.color(kind)
        c.badge.stringValue = change.movedFrom == nil ? Theme.badge(kind) : "R"
        c.badge.textColor = Theme.color(kind)
        c.badge.setAccessibilityLabel(Theme.label(change))
        if change.movedFrom != nil { c.toolTip = (c.toolTip ?? "") + "\n" + Theme.label(change) }
    }
}
