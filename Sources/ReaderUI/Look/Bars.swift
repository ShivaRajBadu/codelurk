import AppKit
import ReaderCore

/// A plain area around the code, with a line along some of its edges.
class PanelView: NSView {
    private let edges: Set<CGRectEdge>
    init(edges: Set<CGRectEdge> = []) { self.edges = edges; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirty: NSRect) {
        Theme.panel.setFill()
        dirty.fill()
        Theme.border.setFill()
        for e in edges { bounds.divided(atDistance: 1, from: e).slice.fill() }
    }
}

/// A button without a frame, which lights up under the pointer.
final class BarButton: HandButton {
    var isChosen = false { didSet { needsDisplay = true; setAccessibilityValue(isChosen ? 1 : 0) } }
    var tint: NSColor = Theme.quietText { didSet { needsDisplay = true } }
    /// The picture isn’t a plain sign.
    var keepsColors = false
    /// A small number in the corner.
    var count = 0 { didSet { needsDisplay = true } }
    private var isInside = false { didSet { if isInside != oldValue { needsDisplay = true } } }
    private let symbolSize: CGFloat

    init(_ symbol: String?, size: CGFloat = 13, title: String = "", help: String, _ target: AnyObject?, _ action: Selector?) {
        symbolSize = size
        super.init(frame: .zero)
        isBordered = false
        self.title = title
        font = .systemFont(ofSize: 11.5)
        self.target = target
        self.action = action
        toolTip = help
        setButtonType(.momentaryChange)
        setAccessibilityLabel(help)
        focusRingType = .default
        if let symbol { set(symbol: symbol) }
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(symbol: String) { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: symbolSize, weight: .regular)); needsDisplay = true }

    private var words: NSAttributedString { NSAttributedString(string: title, attributes: [.font: font!, .foregroundColor: isInside || isChosen ? Theme.panelText : tint]) }
    override var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    override var intrinsicContentSize: NSSize {
        let i = image?.size.width ?? 0, w = title.isEmpty ? 0 : words.size().width.rounded(.up)
        return NSSize(width: i + w + (i > 0 && w > 0 ? 4 : 0) + 12, height: 22)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { isInside = true }
    override func mouseExited(with event: NSEvent) { isInside = false }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill() }

    override func draw(_ dirty: NSRect) {
        if isChosen || isInside && isEnabled { (isChosen ? Theme.chosen : Theme.hover).setFill(); NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill() }
        let color = isChosen || isInside ? Theme.panelText : tint, text = words, w = title.isEmpty ? 0 : text.size().width, i = image?.size ?? .zero
        var x = ((bounds.width - i.width - w - (i.width > 0 && w > 0 ? 4 : 0)) / 2).rounded()
        if let image {
            let r = NSRect(x: x, y: ((bounds.height - i.height) / 2).rounded(), width: i.width, height: i.height)
            let c = keepsColors ? image : NSImage(size: i, flipped: false) { image.draw(in: $0); color.set(); $0.fill(using: .sourceAtop); return true }
            c.draw(in: r, from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.35, respectFlipped: true, hints: nil)
            x += i.width + 4
        }
        if w > 0 { text.draw(at: NSPoint(x: x, y: (bounds.height - text.size().height) / 2)) }
        guard count > 0 else { return }
        let n = NSAttributedString(string: count > 99 ? "99+" : "\(count)", attributes: [.font: NSFont.systemFont(ofSize: 9, weight: .semibold), .foregroundColor: NSColor.white])
        let size = n.size(), width = max(15, size.width + 7), pill = NSRect(x: bounds.maxX - width - 1, y: isFlipped ? bounds.maxY - 16 : 1, width: width, height: 15)
        NSColor(srgbRed: 0.04, green: 0.42, blue: 0.78, alpha: 1).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 7.5, yRadius: 7.5).fill()
        n.draw(at: NSPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2))
    }
}

/// The top of the window: back and forward, the search box, and buttons for its parts. As tall as the window’s own title
/// bar, so the buttons that close the window are in line with it.
final class TitleBar: PanelView {
    static let height: CGFloat = 36
    let back: BarButton, forward: BarButton, side: BarButton, split: BarButton, map: BarButton
    let search = SearchBox()

    init(_ target: ReaderWindow) {
        back = BarButton("arrow.left", help: "Back", target, #selector(ReaderWindow.goBack))
        forward = BarButton("arrow.right", help: "Forward", target, #selector(ReaderWindow.goForward))
        side = BarButton("sidebar.left", help: "Show or hide the sidebar", target, #selector(ReaderWindow.toggleSidebar(_:)))
        split = BarButton("rectangle.split.2x1", help: "Side by side", target, #selector(ReaderWindow.toggleSideBySide))
        map = BarButton("sidebar.right", help: "Show or hide the code map", target, #selector(ReaderWindow.toggleCodeMap))
        super.init(edges: [.minYEdge])
        search.target = target
        search.action = #selector(ReaderWindow.showQuickOpen)
        let right = NSStackView(views: [split, side, map])
        right.spacing = 2
        for v in [back, forward, search, right] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        let centre = search.centerXAnchor.constraint(equalTo: centerXAnchor), width = search.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.36)
        // Both give way to the size of the window, or the widest box would also make for the widest window.
        centre.priority = .init(490)
        width.priority = .init(480)
        NSLayoutConstraint.activate([
            centre, width, search.widthAnchor.constraint(lessThanOrEqualToConstant: 560), search.centerYAnchor.constraint(equalTo: centerYAnchor), search.heightAnchor.constraint(equalToConstant: 24),
            forward.trailingAnchor.constraint(equalTo: search.leadingAnchor, constant: -8), forward.centerYAnchor.constraint(equalTo: centerYAnchor),
            back.trailingAnchor.constraint(equalTo: forward.leadingAnchor, constant: -2), back.centerYAnchor.constraint(equalTo: centerYAnchor), back.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 84),
            right.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10), right.centerYAnchor.constraint(equalTo: centerYAnchor), search.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -10),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Looks like a field with the name of the folder in it. A click opens the box that finds files.
final class SearchBox: HandButton {
    init() {
        super.init(frame: .zero)
        isBordered = false
        title = ""
        toolTip = "Find a file by name (⌘P)"
        setAccessibilityLabel("Find a file by name")
        setContentCompressionResistancePriority(.init(1), for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill() }
    override func draw(_ dirty: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        Theme.background.setFill(); box.fill()
        Theme.border.setStroke(); box.stroke()
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingMiddle
        p.alignment = .center
        let s = NSAttributedString(string: title.isEmpty ? "CodeLurk" : title, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Theme.quietText, .paragraphStyle: p]), h = s.size().height
        s.draw(in: NSRect(x: 10, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - 20, height: h))
    }
}

/// The icons at the left edge: one for each list in the sidebar, and a gear at the bottom.
final class ActivityBar: PanelView {
    static let width: CGFloat = 46
    private(set) var buttons: [BarButton] = []
    let gear = BarButton("gearshape", size: 18, help: "Settings and updates", nil, nil)
    var onChoose: ((SideList) -> Void)?
    /// The gear was clicked. It has to open a menu beside it.
    var onGear: ((NSView) -> Void)?

    init() {
        super.init(edges: [.maxXEdge])
        for (i, (symbol, help)) in [("doc.on.doc", "Files (⌘1)"), ("arrow.triangle.branch", "Changes (⌘2)"), ("magnifyingglass", "Search in all files (⇧⌘F)")].enumerated() {
            let b = BarButton(symbol, size: 18, help: help, self, #selector(chosen))
            b.tag = i
            b.setAccessibilityLabel(["Files", "Changes", "Search"][i])
            b.setAccessibilityRole(.radioButton)
            buttons.append(b)
            b.translatesAutoresizingMaskIntoConstraints = false
            addSubview(b)
            NSLayoutConstraint.activate([b.widthAnchor.constraint(equalToConstant: 36), b.heightAnchor.constraint(equalToConstant: 36), b.centerXAnchor.constraint(equalTo: centerXAnchor), b.topAnchor.constraint(equalTo: topAnchor, constant: 6 + CGFloat(i) * 44)])
        }
        gear.target = self
        gear.action = #selector(showGear)
        gear.translatesAutoresizingMaskIntoConstraints = false
        addSubview(gear)
        NSLayoutConstraint.activate([gear.widthAnchor.constraint(equalToConstant: 36), gear.heightAnchor.constraint(equalToConstant: 36), gear.centerXAnchor.constraint(equalTo: centerXAnchor), gear.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)])
    }
    @objc private func showGear() {
        gear.isChosen = true
        onGear?(gear)
        gear.isChosen = false
    }
    /// Says on the gear that a new version is waiting. Nil if there is none.
    func show(update: String?) {
        gear.count = update == nil ? 0 : 1
        gear.toolTip = update ?? "Settings and updates"
        gear.setAccessibilityLabel(gear.toolTip)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func chosen(_ b: NSButton) { onChoose?(SideList(rawValue: b.tag)!) }
    /// Nil while the sidebar is hidden.
    func show(_ tab: SideList?, changes: Int) {
        for b in buttons { b.isChosen = b.tag == tab?.rawValue }
        buttons[1].count = changes
        buttons[1].setAccessibilityLabel(changes > 0 ? "Changes, \(changes)" : "Changes")
    }
}

/// The line at the bottom of the window.
final class StatusBar: PanelView {
    static let height: CGFloat = 24
    let branch: BarButton, changes: BarButton, live: BarButton, place: BarButton, indent = StatusBar.words(), ending = StatusBar.words(), language = StatusBar.words()
    private static func words() -> NSTextField { let l = NSTextField(labelWithString: ""); l.font = .systemFont(ofSize: 11.5); l.textColor = Theme.quietText; return l }

    init(_ target: ReaderWindow) {
        branch = BarButton("arrow.triangle.branch", size: 11, help: "Compare with another version", target, #selector(ReaderWindow.showComparisons))
        changes = BarButton("circle.lefthalf.filled", size: 11, help: "Show the changes", target, #selector(ReaderWindow.showChanged))
        live = BarButton("dot.radiowaves.left.and.right", size: 11, title: "Follow", help: "Follow live edits (⌘L)", target, #selector(ReaderWindow.toggleFollow))
        place = BarButton(nil, help: "Go to a line", target, #selector(ReaderWindow.showGoToLine))
        super.init(edges: [.maxYEdge])
        let left = NSStackView(views: [branch, changes, live]), right = NSStackView(views: [place, indent, ending, language])
        left.spacing = 4
        right.spacing = 14
        for s in [left, right] { s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s); s.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true }
        branch.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        NSLayoutConstraint.activate([left.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), right.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), right.leadingAnchor.constraint(greaterThanOrEqualTo: left.trailingAnchor, constant: 10)])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// A row in the lists of the sidebar: a quiet, rounded selection, and lines that show how deep a file is.
final class PanelRow: NSTableRowView {
    override func drawSelection(in dirty: NSRect) { Theme.chosen.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 0.5), xRadius: 5, yRadius: 5).fill() }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override func resetCursorRects() { addHand() }
    override var isSelected: Bool { didSet { needsDisplay = true } }
    private var isInside = false { didSet { if isInside != oldValue { needsDisplay = true } } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { isInside = true }
    override func mouseExited(with event: NSEvent) { isInside = false }
    override func prepareForReuse() { super.prepareForReuse(); isInside = false }
    var guides: [CGFloat] = [] { didSet { if guides != oldValue { needsDisplay = true } } }
    override func drawBackground(in dirty: NSRect) {
        super.drawBackground(in: dirty)
        if isInside, !isSelected { Theme.hover.withAlphaComponent(0.09).setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 0.5), xRadius: 5, yRadius: 5).fill() }
        Theme.guide.setFill()
        for x in guides { NSRect(x: x, y: 0, width: 1, height: bounds.height).fill(using: .sourceOver) }
    }
}
