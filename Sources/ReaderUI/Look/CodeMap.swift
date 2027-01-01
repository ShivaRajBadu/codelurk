import AppKit
import ReaderCore

/// The file in small, beside the code. In a long file it moves along, so it only ever looks at as many rows as fit.
final class CodeMap: NSView {
    static let width: CGFloat = 96
    static let rowHeight: CGFloat = 2
    /// Wide enough for the usual line length.
    private static let columns = 110
    weak var textView: CodeTextView?
    /// Called with the height in the text that should be in the middle.
    var onGo: ((CGFloat) -> Void)?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    private var isInside = false { didSet { if isInside != oldValue { needsDisplay = true } } }

    private var clip: NSRect { textView?.enclosingScrollView?.contentView.bounds ?? .zero }
    /// The rows on screen in the code.
    private var shown: (from: CGFloat, to: CGFloat) {
        guard let t = textView, !t.rows.isEmpty else { return (0, 0) }
        func row(_ y: CGFloat) -> CGFloat { let i = t.row(atY: y); return CGFloat(i) + min(1, max(0, (y - t.y(ofRow: i)) / t.height(ofRow: i))) }
        return (row(clip.minY), row(clip.maxY))
    }
    /// How far the small text is moved up.
    var offset: CGFloat {
        guard let t = textView else { return 0 }
        let extra = CGFloat(t.rows.count) * Self.rowHeight + 8 - bounds.height, room = t.textHeight - clip.height
        return extra <= 0 || room <= 0 ? 0 : (min(1, max(0, clip.minY / room)) * extra).rounded()
    }
    var visibleRows: Range<Int> {
        guard let t = textView, !t.rows.isEmpty else { return 0..<0 }
        let first = min(t.rows.count, Int(offset / Self.rowHeight))
        return first..<min(t.rows.count, first + Int(bounds.height / Self.rowHeight) + 1)
    }

    override func draw(_ dirty: NSRect) {
        Theme.background.setFill()
        bounds.fill()
        guard let t = textView, let context = NSGraphicsContext.current?.cgContext else { return }
        let rows = visibleRows, all = t.rows, text = t.text, top = 4 - offset, h = Self.rowHeight, unit = (bounds.width - 8) / CGFloat(Self.columns)
        var plain: [CGRect] = [], colored: [TokenKind: [CGRect]] = [:]
        for i in rows {
            let y = top + CGFloat(i) * h, row = all[i]
            if row.kind == .added || row.kind == .removed { (row.kind == .added ? Theme.addedRow : Theme.removedRow).setFill(); NSRect(x: 0, y: y, width: bounds.width, height: h).fill(using: .sourceOver) }
            let r = t.characters(ofRow: i), end = min(NSMaxRange(r), r.location + Self.columns)
            var k = t.sheet.firstToken(endingAfter: r.location), column = 0, at = r.location
            /// Adds a word, or a part of one with its own colour.
            func add(_ from: Int, _ to: Int, _ kind: TokenKind?) {
                let box = CGRect(x: 4 + CGFloat(from) * unit, y: y, width: CGFloat(to - from) * unit, height: h - 0.6)
                if let kind { colored[kind, default: []].append(box) } else { plain.append(box) }
            }
            var start: Int?, kind: TokenKind?
            while at < end, column < Self.columns {
                let c = text.units[at]
                while k < text.tokens.count, Int(text.tokens[k].start + text.tokens[k].length) <= at { k += 1 }
                let now = k < text.tokens.count && Int(text.tokens[k].start) <= at ? text.tokens[k].kind : nil, isSpace = c == 32 || c == 9
                if let s = start, isSpace || now != kind { add(s, column, kind); start = nil }
                if !isSpace, start == nil { start = column; kind = now }
                column += c == 9 ? Indentation.tab : 1
                at += 1
            }
            if let s = start { add(s, min(column, Self.columns), kind) }
        }
        context.setFillColor(Theme.text.withAlphaComponent(0.42).cgColor)
        context.fill(plain)
        for (kind, boxes) in colored { context.setFillColor(Theme.color(kind).withAlphaComponent(0.6).cgColor); context.fill(boxes) }
        let s = shown
        if t.textHeight > clip.height {
            Theme.hover.withAlphaComponent(isInside ? 0.26 : 0.14).setFill()
            NSRect(x: 0, y: top + s.from * h, width: bounds.width, height: max(8, (s.to - s.from) * h)).fill(using: .sourceOver)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { isInside = true }
    override func mouseExited(with event: NSEvent) { isInside = false }

    override func resetCursorRects() { addHand() }

    private var grab: (y: CGFloat, start: CGFloat)?
    override func mouseDown(with e: NSEvent) { press(at: convert(e.locationInWindow, from: nil).y) }
    override func mouseDragged(with e: NSEvent) { drag(to: convert(e.locationInWindow, from: nil).y) }
    override func mouseUp(with e: NSEvent) { grab = nil }
    /// A click beside the part on screen goes there. Holding that part moves it.
    func press(at y: CGFloat) {
        guard let t = textView, !t.rows.isEmpty else { return }
        let row = (y - 4 + offset) / Self.rowHeight, s = shown
        if row < s.from || row > s.to { let i = min(t.rows.count - 1, max(0, Int(row))); onGo?(t.y(ofRow: i) + t.height(ofRow: i) / 2) }
        grab = (y, clip.minY)
    }
    func drag(to y: CGFloat) {
        guard let grab, let t = textView else { return }
        // The part on screen has to stay under the pointer, from the top of the map to its end.
        let room = t.textHeight - clip.height, all = CGFloat(t.rows.count) * Self.rowHeight + 8, part = clip.height / max(1, t.textHeight) * all
        let way = max(1, min(all, bounds.height) - part)
        if room > 0 { onGo?(min(max(0, grab.start + (y - grab.y) / way * room), room) + clip.height / 2) }
    }
    // The code itself is read by VoiceOver.
    override func isAccessibilityElement() -> Bool { false }
}
