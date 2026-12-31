import AppKit
import ReaderCore

/// An open file. Only its place is remembered; the text is loaded again when shown, so tabs cost no memory.
struct Tab: Equatable {
    let path: String
    /// Kept open. The one tab that isn't is reused by the next file you look at.
    var kept = false
    /// The line at the top, and the change on screen, when it was left.
    var line: Int32 = 0
    var seen: Change?
    var wasLeft = false
}

private final class TabItem: NSView {
    let path: String
    private let onSelect: () -> Void, onKeep: () -> Void
    private let isCurrent: Bool
    override var isFlipped: Bool { true }

    init(tab: Tab, title: String, isCurrent: Bool, color: NSColor, onSelect: @escaping () -> Void, onKeep: @escaping () -> Void, close: NSButton) {
        path = tab.path; self.isCurrent = isCurrent; self.onSelect = onSelect; self.onKeep = onKeep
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
            close.centerYAnchor.constraint(equalTo: centerYAnchor), close.widthAnchor.constraint(equalToConstant: 18),
            heightAnchor.constraint(equalToConstant: TabBar.height),
        ])
        toolTip = tab.kept ? tab.path.visible : tab.path.visible + "\nDouble-click to keep this tab open"
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)
        setAccessibilityValue(isCurrent ? 1 : 0)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityPerformPress() -> Bool { onSelect(); return true }
    override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { onKeep() } else { onSelect() } }
    override func draw(_ dirty: NSRect) {
        if isCurrent {
            Theme.background.setFill(); bounds.fill()
            Theme.accent.setFill(); NSRect(x: 0, y: 0, width: bounds.width - 1, height: 1.5).fill()
        }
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

    func update(_ tabs: [Tab], current: String?, changes: [String: Change]) {
        let relevant = changes.filter { c in tabs.contains { $0.path == c.key } }
        // Scrolling changes `line` only, which the bar doesn't show.
        if tabs.map(\.path) == shown.0.map(\.path), tabs.map(\.kept) == shown.0.map(\.kept), current == shown.1, relevant.mapValues(\.kind) == shown.2.mapValues(\.kind) { return }
        shown = (tabs, current, relevant)
        let names = Dictionary(grouping: tabs) { ($0.path as NSString).lastPathComponent }
        titles = tabs.map { t in
            let name = (t.path as NSString).lastPathComponent, folder = ((t.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
            return names[name]!.count > 1 ? (folder.isEmpty ? "./" : folder + "/") + name : name
        }.map(\.visible)
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (t, title) in zip(tabs, titles) {
            let path = t.path
            let close = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close \(title)")!, target: self, action: #selector(closeClicked))
            close.isBordered = false
            close.imageScaling = .scaleProportionallyDown
            close.symbolConfiguration = .init(pointSize: 9, weight: .medium)
            close.contentTintColor = .secondaryLabelColor
            close.identifier = .init(path)
            stack.addArrangedSubview(TabItem(tab: t, title: title, isCurrent: path == current, color: relevant[path].map { Theme.color($0.kind) } ?? (path == current ? Theme.panelText : Theme.quietText),
                                             onSelect: { [weak self] in self?.onSelect?(path) }, onKeep: { [weak self] in self?.onKeep?(path) }, close: close))
        }
        layoutSubtreeIfNeeded()
        if let item = stack.arrangedSubviews.first(where: { ($0 as? TabItem)?.path == current }) { item.scrollToVisible(item.bounds) }
    }

    @objc private func closeClicked(_ b: NSButton) { if let p = b.identifier?.rawValue { onClose?(p) } }
}
