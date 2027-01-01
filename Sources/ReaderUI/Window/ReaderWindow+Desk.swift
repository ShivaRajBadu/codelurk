import AppKit
import ReaderCore

/// What the desk needs from its window.
extension ReaderWindow: DeskView {
    // MARK: The open file

    var screen: Sheet.Screen { code.textView.screen }
    var page: OpenPage? { code.preview }
    func pageKind(_ rel: String) -> PageKind? { PreviewType.forFile(rel)?.kind }
    func renderer(asPage: Bool) -> Renderer? {
        let scroller = NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return PageRenderer(size: asPage ? code.fontSize + 1 : nil, width: code.bounds.width - scroller)
    }
    var isFinding: Bool { code.isFinding }
    func endFinding() { code.endFinding() }

    func show(_ document: Document, at position: Sheet.Position, anchor: Sheet.Anchor?) {
        showOld(document)
        code.show(document, position: position, anchor: anchor)
        sync(from: code)
    }
    func show(message: String) {
        note?.popover.close()
        showOld(Document())
        code.show(message: message)
    }
    func go(to place: Sheet.Arrival) { code.go(to: place) }
    func bring(_ place: Range<Int>) {
        let text = code.textView, range = NSRange(place)
        text.selectionChanged()
        text.scrollRangeToVisible(range, margin: text.visibleRect.height / 4)
        text.flash(range)
        window?.makeFirstResponder(text)
    }

    // MARK: Around it

    func opened(_ root: String) {
        let name = root.lastComponent.visible
        window?.title = name
        titleBar.search.title = name
        window?.representedURL = URL(fileURLWithPath: root)
        sidebar.setRoot(root)
        code.host.root = root
    }
    func updateChanges(_ folders: Set<String>) { sidebar.updateChanges(folders) }
    func counted(_ rel: String?) { sidebar.showCount(of: rel) }
    func updateComparisons() { sidebar.updateComparisons() }
    func reveal(_ rel: String?) { sidebar.reveal(rel) }
    func show(_ list: SideList) {
        if isSidebarHidden { split.splitViewItems[0].isCollapsed = false }
        sidebar.showTab(list)
        updateBars()
    }
    func announce(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
    func showQuick(isNew: Bool) { if let window { quickOpen.update(over: window, isNew: isNew) } }
    func typeSearch(_ words: String?) { sidebar.search.focus(with: words) }

    func show(_ line: Blame?) {
        blame?.popover.close()
        blame = nil
        guard let line else { return }
        let box = BlamePopover(line, onShow: { [weak self] in self?.desk.showCommit(of: line) }, onCopy: { [weak self] in self?.desk.copyHash(of: line) })
        blame = box
        if window?.isVisible == true { box.popover.show(relativeTo: code.selectionRect, of: code.textView, preferredEdge: .maxY) }
    }

    func write(_ empty: AgentNote) {
        // The box takes a moment to close. By then the next comment may be for other lines, so it gets a box of its own.
        let box = NotePopover(place: empty.place, onCopy: { [weak self] in self?.note = nil; self?.desk.copy(empty.saying($0)) },
                              onAdd: { [weak self] in self?.note = nil; self?.desk.add(empty.saying($0)) })
        note = box
        let place = sideInUse.selectionPlace
        if window?.isVisible == true { box.popover.show(relativeTo: place.rect, of: place.view, preferredEdge: .maxY); box.view.window?.makeFirstResponder(box.field) }
    }

    // MARK: The system

    func keep(_ options: Options) { Settings.options = options }
    func optionsChanged(from old: Options) {
        for v in [code, oldCode].compactMap({ $0 }) {
            if desk.options.textSize != old.textSize { v.updateFontSize() }
            v.updateWrapping()
        }
    }
    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
    func openWindow(_ path: String) { onOpenFolder?(URL(fileURLWithPath: path)) }
    func closeWindow() { window?.performClose(nil) }
}
