import AppKit

extension NSView {
    /// Shows a hand over what can be clicked. For `resetCursorRects`.
    func addHand(_ place: NSRect? = nil) { let r = place?.intersection(visibleRect) ?? visibleRect; if !r.isEmpty { addCursorRect(r, cursor: .pointingHand) } }
}

/// A button that shows a hand.
class HandButton: NSButton {
    override func resetCursorRects() { if isEnabled { addHand() } }
    override var isEnabled: Bool { didSet { if isEnabled != oldValue { window?.invalidateCursorRects(for: self) } } }
}

/// A button that draws itself, and looks different under the pointer.
class HoverButton: HandButton {
    private(set) var isInside = false { didSet { if isInside != oldValue { needsDisplay = true } } }
    /// How round its corners are, also those of the frame that shows where the keyboard is.
    var radius: CGFloat { 5 }
    var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius) }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { isInside = true }
    override func mouseExited(with event: NSEvent) { isInside = false }
}

/// A flat button. The main one of a group is filled with the accent colour.
final class FlatButton: HoverButton {
    var isMain: Bool { didSet { needsDisplay = true } }
    /// The keys that do the same, shown beside the title.
    var keys = "" { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    private let isLarge: Bool
    override var radius: CGFloat { isLarge ? 7 : 5 }

    init(_ title: String, isMain: Bool = false, isLarge: Bool = false, target: AnyObject? = nil, action: Selector? = nil) {
        self.isMain = isMain
        self.isLarge = isLarge
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        font = .systemFont(ofSize: isLarge ? 13 : 11.5, weight: .medium)
        setButtonType(.momentaryChange)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    private var words: NSAttributedString {
        let color = isMain ? NSColor.white : Theme.panelText
        let s = NSMutableAttributedString(string: title, attributes: [.font: font!, .foregroundColor: color])
        if !keys.isEmpty { s.append(NSAttributedString(string: "   " + keys, attributes: [.font: NSFont.systemFont(ofSize: font!.pointSize), .foregroundColor: color.withAlphaComponent(0.9)])) }
        return s
    }
    override var intrinsicContentSize: NSSize { NSSize(width: words.size().width.rounded(.up) + (isLarge ? 32 : 20), height: isLarge ? 32 : 21) }
    override func draw(_ dirty: NSRect) {
        let on = isEnabled ? 1 : 0.4
        (isMain ? Theme.mainButton : Theme.chosen).withAlphaComponent(on).setFill()
        shape.fill()
        if isEnabled, isInside || isHighlighted { (isMain ? NSColor(white: isHighlighted ? 0 : 1, alpha: 0.14) : Theme.text.withAlphaComponent(isHighlighted ? 0.14 : 0.07)).setFill(); shape.fill() }
        let s = words, size = s.size()
        NSGraphicsContext.current?.cgContext.setAlpha(on)
        s.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

/// A menu that opens from a flat field.
final class FlatPopUp: NSPopUpButton {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    override var intrinsicContentSize: NSSize { NSSize(width: super.intrinsicContentSize.width, height: 25) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill() }
    override func resetCursorRects() { if isEnabled { addHand() } }
    private var words: NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: titleOfSelectedItem ?? "", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Theme.panelText, .paragraphStyle: p])
    }
    private var left: CGFloat { selectedItem?.image == nil ? 9 : 27 }
    /// As wide as what is chosen, not as the widest of all.
    var tight: CGFloat { (words.size().width + left + 27).rounded(.up) }
    override func draw(_ dirty: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        Theme.background.setFill(); box.fill()
        Theme.border.setStroke(); box.stroke()
        let s = words, h = s.size().height
        if let image = selectedItem?.image {
            let r = NSRect(x: 8, y: (bounds.height - 14) / 2, width: 14, height: 14), i = image.size, k = min(1, 14 / max(i.width, i.height))
            let place = NSRect(x: r.midX - i.width * k / 2, y: r.midY - i.height * k / 2, width: i.width * k, height: i.height * k)
            // A plain sign takes the colour of the words.
            let c = image.isTemplate ? NSImage(size: place.size, flipped: false) { image.draw(in: $0); Theme.panelText.set(); $0.fill(using: .sourceAtop); return true } : image
            c.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        s.draw(in: NSRect(x: left, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - left - 23, height: h))
        let x = bounds.maxX - 17, y = bounds.midY, arrow = NSBezierPath(), d: CGFloat = isFlipped ? 2 : -2
        arrow.move(to: NSPoint(x: x, y: y - d)); arrow.line(to: NSPoint(x: x + 4, y: y + d)); arrow.line(to: NSPoint(x: x + 8, y: y - d))
        arrow.lineWidth = 1.4
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        Theme.quietText.setStroke()
        arrow.stroke()
    }
}

/// The root of the window. A folder or file can be dropped anywhere on it.
final class DropView: PanelView {
    var onDrop: ((URL) -> Void)?
    init() { super.init(); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { fatalError() }
    private func urls(_ info: NSDraggingInfo) -> [URL] { info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { urls(info).isEmpty ? [] : .generic }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let all = urls(info)
        for u in all { onDrop?(u) }
        return !all.isEmpty
    }
}
