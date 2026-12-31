import AppKit
import ReaderCore

/// Line numbers, with a mark beside changed lines.
final class GutterView: NSView {
    /// Beside the current version, old lines show their own numbers.
    var numbersRemoved = false
    weak var textView: CodeTextView?
    var font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    override var isFlipped: Bool { true }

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
