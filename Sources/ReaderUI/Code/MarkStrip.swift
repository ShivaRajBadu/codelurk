import AppKit

/// A thin strip beside the scroll bar with marks for places in the whole file. Clicking a mark goes there.
final class MarkStrip: NSView {
    enum Kind: UInt8 { case added = 1, removed = 2 }
    struct Mark: Equatable { var rows: Range<Int>; let kind: Kind }
    static let width: CGFloat = 9

    var marks: [Mark] = [] { didSet { drawn = nil; needsDisplay = true } }
    weak var textView: CodeTextView?
    /// Called with the row of the mark that was clicked, or with only the place in the text.
    var onClick: ((_ row: Int?, _ y: CGFloat) -> Void)?

    /// What each point of the height shows, kept until the text or the height changes. Marks at the same point are merged.
    private var drawn: (height: CGFloat, text: CGFloat, points: [UInt8])?
    override var isFlipped: Bool { true }

    /// Draws again if the text or the strip has another height.
    func update() { if let drawn, let textView, drawn.height != bounds.height || drawn.text != textView.textHeight { needsDisplay = true } }

    private var scale: CGFloat { min(1, bounds.height / max(1, textView?.textHeight ?? 1)) }
    private func place(_ m: Mark) -> ClosedRange<Int> {
        guard let textView else { return 0...0 }
        let last = max(0, Int(bounds.height) - 1), top = min(max(0, last - 2), Int(textView.y(ofRow: m.rows.lowerBound) * scale))
        let bottom = Int((textView.y(ofRow: m.rows.upperBound - 1) + textView.height(ofRow: m.rows.upperBound - 1)) * scale) - 1
        return top...min(last, max(top + 2, bottom)) // Tall enough to see and click.
    }

    func points() -> [UInt8] {
        guard let textView, bounds.height >= 1 else { return [] }
        if let drawn, drawn.height == bounds.height, drawn.text == textView.textHeight { return drawn.points }
        var p = [UInt8](repeating: 0, count: Int(bounds.height))
        for m in marks { for y in place(m) { p[y] |= m.kind.rawValue } }
        drawn = (bounds.height, textView.textHeight, p)
        return p
    }

    override func draw(_ dirty: NSRect) {
        Theme.background.setFill()
        bounds.fill()
        let p = points()
        var y = 0
        while y < p.count {
            var end = y + 1
            while end < p.count, p[end] == p[y] { end += 1 }
            let r = NSRect(x: 2, y: y, width: Int(Self.width) - 4, height: end - y), half = r.divided(atDistance: r.width / 2, from: .minXEdge)
            if p[y] == 3 { Theme.removed.setFill(); half.slice.fill(); Theme.added.setFill(); half.remainder.fill() }
            else if p[y] != 0 { (p[y] == 1 ? Theme.added : Theme.removed).setFill(); r.fill() }
            y = end
        }
    }

    override func mouseDown(with e: NSEvent) { click(at: convert(e.locationInWindow, from: nil).y) }
    func click(at y: CGFloat) {
        func distance(_ m: Mark) -> CGFloat { let p = place(m); return max(0, CGFloat(p.lowerBound) - y, y - CGFloat(p.upperBound + 1)) }
        let near = marks.min { distance($0) < distance($1) }
        onClick?(near.flatMap { distance($0) <= 3 ? $0.rows.lowerBound : nil }, y / scale)
    }

    // The same places are reached with Next Change.
    override func isAccessibilityElement() -> Bool { false }
}
