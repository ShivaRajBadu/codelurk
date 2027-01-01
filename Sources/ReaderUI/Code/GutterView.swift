import AppKit
import ReaderCore

/// Line numbers, with a mark beside changed lines.
final class GutterView: NSView {
    /// Beside the current version, old lines show their own numbers.
    var numbersRemoved = false
    weak var textView: CodeTextView?
    var font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    override var isFlipped: Bool { true }

    // MARK: Collapsing

    /// A function was clicked, by its first line.
    var onFold: ((Fold) -> Void)?
    private var parts: [Int32: Fold] = [:], closed: Set<Fold> = []
    private var isInside = false { didSet { if isInside != oldValue { needsDisplay = true } } }

    func show(_ doc: Document) {
        parts = Dictionary((doc.folding?.parts ?? []).map { ($0.fold.line, $0.fold) }, uniquingKeysWith: { a, _ in a })
        closed = doc.folds
        window?.invalidateCursorRects(for: self)
    }
    /// What begins on a row.
    private func fold(_ row: Row) -> Fold? { onFold != nil && row.isCurrent ? parts[row.line] : nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    /// A hand over the arrows, and over the numbers of collapsed rows.
    override func resetCursorRects() {
        guard let textView, let clip = textView.enclosingScrollView?.contentView else { return }
        for i in textView.rowRange(in: clip.bounds) where fold(textView.rows[i]) != nil { addHand(convert(NSRect(x: 0, y: textView.y(ofRow: i), width: 0, height: textView.height(ofRow: i)), from: textView).insetBy(dx: -bounds.width, dy: 0).intersection(bounds)) }
    }
    override func mouseEntered(with event: NSEvent) { isInside = true }
    override func mouseExited(with event: NSEvent) { isInside = false }
    override func mouseDown(with event: NSEvent) { click(at: convert(event.locationInWindow, from: nil)) }
    func click(at place: NSPoint) {
        guard let textView, !textView.rows.isEmpty else { return }
        let i = textView.row(atY: textView.convert(place, from: self).y)
        if textView.rows.indices.contains(i), let f = fold(textView.rows[i]) { onFold?(f) }
    }

    /// Collapsed parts always have an arrow, others while the pointer is over the numbers.
    private func drawArrow(_ row: Row, _ y: CGFloat, _ height: CGFloat) {
        guard let f = fold(row), isInside || closed.contains(f) else { return }
        let size = max(5, font.pointSize * 0.5), path = NSBezierPath(), x: CGFloat = 4, middle = y + height / 2
        if closed.contains(f) {
            path.move(to: NSPoint(x: x + size * 0.2, y: middle - size / 2)); path.line(to: NSPoint(x: x + size * 0.75, y: middle)); path.line(to: NSPoint(x: x + size * 0.2, y: middle + size / 2))
        } else {
            path.move(to: NSPoint(x: x, y: middle - size * 0.25)); path.line(to: NSPoint(x: x + size / 2, y: middle + size * 0.3)); path.line(to: NSPoint(x: x + size, y: middle - size * 0.25))
        }
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        (closed.contains(f) ? NSColor.controlAccentColor : Theme.lineNumber).setStroke()
        path.stroke()
    }

    override func draw(_ dirty: NSRect) {
        Theme.background.setFill()
        bounds.fill()
        guard let textView, let clip = textView.enclosingScrollView?.contentView else { return }
        let clipFrame = convert(clip.bounds, from: clip)
        NSBezierPath(rect: NSRect(x: 0, y: clipFrame.minY, width: bounds.width, height: clipFrame.height)).addClip()
        for i in textView.rowRange(in: clip.bounds) {
            let row = textView.rows[i]
            let y = convert(NSPoint(x: 0, y: textView.y(ofRow: i)), from: textView).y
            if y < clipFrame.minY - textView.height(ofRow: i) { continue }
            if row.kind == .filler || row.kind == .gap { continue }
            drawArrow(row, y, textView.lineHeight)
            var color = Theme.lineNumber
            if row.kind != .same {
                color = row.kind == .added ? Theme.added : Theme.removed
                color.setFill()
                NSRect(x: bounds.width - 4, y: y, width: 3, height: textView.height(ofRow: i)).fill()
            }
            let label = (row.kind == .removed && !numbersRemoved ? "−" : String(row.line + 1)) as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: bounds.width - 12 - size.width, y: y + (textView.lineHeight - size.height) / 2), withAttributes: attributes)
        }
    }
}
