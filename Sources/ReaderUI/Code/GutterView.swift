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

    // MARK: Places, from left to right

    /// How much wider it is than the numbers.
    static let room: CGFloat = 28
    /// An arrow for collapsing, then the numbers, and right beside the code a plus sign for a comment.
    private static let arrow: CGFloat = 16, plus: CGFloat = 16

    /// The row under the pointer, here or in the code. It gets a plus sign.
    var pointed: Int? { didSet { if pointed != oldValue { for i in [oldValue, pointed] { i.map(plusPlace).map(setNeedsDisplay) } } } }
    private func canComment(_ i: Int) -> Bool { textView.map { $0.asking != nil && $0.rows.indices.contains(i) && $0.rows[i].kind != .filler && $0.rows[i].kind != .gap } ?? false }
    private func plusPlace(_ i: Int) -> NSRect {
        guard let textView, textView.rows.indices.contains(i) else { return .zero }
        let size = min(14, textView.lineHeight - 2), y = convert(NSPoint(x: 0, y: textView.y(ofRow: i)), from: textView).y
        return NSRect(x: bounds.width - size - 0.5, y: y + (textView.lineHeight - size) / 2, width: size, height: size)
    }
    private func drawPlus() {
        guard let i = pointed, canComment(i) else { return }
        let r = plusPlace(i), c = NSPoint(x: r.midX, y: r.midY), d = r.width * 0.24, sign = NSBezierPath()
        Theme.background.setFill(); r.insetBy(dx: -1, dy: -3).fill() // Over the mark of a changed line.
        (isInside ? Theme.mainButton : Theme.chosen).setFill()
        NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
        sign.move(to: NSPoint(x: c.x - d, y: c.y)); sign.line(to: NSPoint(x: c.x + d, y: c.y)); sign.move(to: NSPoint(x: c.x, y: c.y - d)); sign.line(to: NSPoint(x: c.x, y: c.y + d))
        sign.lineWidth = 1.5
        sign.lineCapStyle = .round
        (isInside ? NSColor.white : Theme.panelText).setStroke()
        sign.stroke()
    }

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
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    /// A hand over the arrows and the plus signs.
    override func resetCursorRects() {
        guard let textView, let clip = textView.enclosingScrollView?.contentView else { return }
        func rows(_ x: CGFloat, _ width: CGFloat, _ counts: (Int) -> Bool) {
            for i in textView.rowRange(in: clip.bounds) where counts(i) {
                let y = convert(NSPoint(x: 0, y: textView.y(ofRow: i)), from: textView).y
                addHand(NSRect(x: x, y: y, width: width, height: textView.height(ofRow: i)).intersection(bounds))
            }
        }
        rows(0, Self.arrow) { fold(textView.rows[$0]) != nil }
        rows(bounds.width - Self.plus, Self.plus, canComment)
    }
    private func row(_ event: NSEvent) -> Int? { textView.flatMap { $0.rowUnder($0.convert(event.locationInWindow, from: nil).y) } }
    override func mouseMoved(with event: NSEvent) { pointed = row(event) }
    override func mouseEntered(with event: NSEvent) { isInside = true; pointed = row(event) }
    override func mouseExited(with event: NSEvent) { isInside = false; pointed = nil }

    /// The plus sign was pressed. When the button is up again, the box opens.
    private var isCommenting = false
    private var pressed: Int?
    override func mouseDown(with event: NSEvent) {
        guard let textView, let i = row(event) else { return }
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        let x = convert(event.locationInWindow, from: nil).x
        if x < Self.arrow, let f = fold(textView.rows[i]) { onFold?(f); return }
        guard canComment(i) else { return }
        isCommenting = x >= bounds.width - Self.plus
        pressed = i
        choose(i, extends: event.modifierFlags.contains(.shift), keeps: isCommenting)
    }
    /// Chooses a whole row, as a click on its number does in other apps.
    /// - Parameter keeps: What is selected stays so if the row is a part of it.
    private func choose(_ i: Int, extends: Bool, keeps: Bool) {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        let place = textView.characters(ofRow: i), now = textView.sheet.selection
        if keeps, !extends, !now.isEmpty, now.overlaps(place.location..<NSMaxRange(place) + 1) { return }
        textView.press(at: place.location, by: .row, extends: extends)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let textView, let pressed else { return }
        // What was selected already is kept only as long as the pointer stays on that line.
        if !textView.isPicking { if row(event) == pressed { return }; textView.press(at: textView.characters(ofRow: pressed).location, by: .row, extends: false) }
        textView.mouseDragged(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        pressed = nil
        guard isCommenting else { textView?.mouseUp(with: event); return }
        isCommenting = false
        _ = textView?.endPicking()
        textView?.asking?.open()
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let i = row(event), canComment(i) else { return }
        choose(i, extends: false, keeps: true)
        textView?.isPicking = false
        textView?.asking?.openMenu(nil)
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
            label.draw(at: NSPoint(x: bounds.width - Self.plus - size.width, y: y + (textView.lineHeight - size.height) / 2), withAttributes: attributes)
        }
        drawPlus()
    }
}
