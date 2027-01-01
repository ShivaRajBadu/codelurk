import AppKit
import ReaderCore

private final class TabItem: NSView {
    let path: String
    private let onSelect: () -> Void, onKeep: () -> Void
    private let isCurrent: Bool, close: BarButton
    override var isFlipped: Bool { true }
    /// Other tabs show their cross only under the pointer. It can be used all the time.
    private var isInside = false { didSet { close.alphaValue = isInside || isCurrent ? 1 : 0; if isInside != oldValue { needsDisplay = true } } }

    init(tab: Tab, title: String, isCurrent: Bool, color: NSColor, onSelect: @escaping () -> Void, onKeep: @escaping () -> Void, close: BarButton) {
        path = tab.path; self.isCurrent = isCurrent; self.onSelect = onSelect; self.onKeep = onKeep; self.close = close
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: title)
        let font = NSFont.systemFont(ofSize: 12, weight: isCurrent ? .medium : .regular)
        label.font = tab.kept ? font : NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        label.textColor = color
        label.lineBreakMode = .byTruncatingMiddle
        let icon = NSImageView(image: FileIcon.file(tab.path))
        for v in [icon, label, close] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11), icon.centerYAnchor.constraint(equalTo: centerYAnchor), icon.widthAnchor.constraint(equalToConstant: 16), label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6), label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 220),
            close.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 4), close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            close.centerYAnchor.constraint(equalTo: centerYAnchor), close.widthAnchor.constraint(equalToConstant: 20), close.heightAnchor.constraint(equalToConstant: 20),
            heightAnchor.constraint(equalToConstant: TabBar.height),
        ])
        toolTip = tab.kept ? tab.path.visible : tab.path.visible + "\nDouble-click to keep this tab open"
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)
        setAccessibilityValue(isCurrent ? 1 : 0)
        close.alphaValue = isCurrent ? 1 : 0
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        // After one is closed, the next is under the pointer without having been entered.
        if let window, window.isKeyWindow { isInside = visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }
    override func mouseEntered(with event: NSEvent) { isInside = true }
    override func mouseExited(with event: NSEvent) { isInside = false }
    override func otherMouseUp(with e: NSEvent) { if e.buttonNumber == 2, bounds.contains(convert(e.locationInWindow, from: nil)) { close.performClick(nil) } }
    override func accessibilityPerformPress() -> Bool { onSelect(); return true }
    override func resetCursorRects() { addHand() }
    override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { onKeep() } else { onSelect() } }
    override func draw(_ dirty: NSRect) {
        if isCurrent {
            Theme.background.setFill(); bounds.fill()
            Theme.accent.setFill(); NSRect(x: 0, y: 0, width: bounds.width - 1, height: 1.5).fill()
        } else if isInside { Theme.hover.withAlphaComponent(0.09).setFill(); bounds.fill(using: .sourceOver) }
        Theme.border.setFill()
        NSRect(x: bounds.maxX - 1, y: 0, width: 1, height: bounds.height).fill()
    }
}

final class TabBar: NSView {
    static let height: CGFloat = 35
    var onSelect: ((String) -> Void)?
    var onKeep: ((String) -> Void)?
    var onClose: ((String) -> Void)?
    private let stack = NSStackView(), scroll = NSScrollView()
    private(set) var titles: [String] = []
    private var shown: ([Tab], String?, [String: Change]) = ([], nil, [:])

    override init(frame: NSRect) {
        super.init(frame: frame)
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = stack
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor), stack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), stack.heightAnchor.constraint(equalToConstant: TabBar.height),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel("Open files")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirty: NSRect) {
        Theme.panel.setFill(); bounds.fill()
        Theme.border.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }

    func update(_ desk: Desk) {
        let tabs = desk.tabs, current = desk.current, relevant = desk.changes.filter { c in tabs.contains { $0.path == c.key } }
        // Scrolling changes `line` only, which the bar doesn't show.
        if tabs.map(\.path) == shown.0.map(\.path), tabs.map(\.kept) == shown.0.map(\.kept), current == shown.1, relevant.mapValues(\.kind) == shown.2.mapValues(\.kind) { return }
        shown = (tabs, current, relevant)
        titles = desk.tabTitles
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (t, title) in zip(tabs, titles) {
            let path = t.path
            let close = BarButton("xmark", size: 9.5, help: "Close \(title)", self, #selector(closeClicked))
            close.toolTip = path == current ? "Close (⌘W)" : "Close"
            close.identifier = .init(path)
            stack.addArrangedSubview(TabItem(tab: t, title: title, isCurrent: path == current, color: relevant[path].map { Theme.color($0.kind) } ?? (path == current ? Theme.panelText : Theme.quietText),
                                             onSelect: { [weak self] in self?.onSelect?(path) }, onKeep: { [weak self] in self?.onKeep?(path) }, close: close))
        }
        layoutSubtreeIfNeeded()
        if let item = stack.arrangedSubviews.first(where: { ($0 as? TabItem)?.path == current }) { item.scrollToVisible(item.bounds) }
    }

    @objc private func closeClicked(_ b: NSButton) { if let p = b.identifier?.rawValue { onClose?(p) } }
}
